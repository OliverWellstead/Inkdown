import Foundation

// MARK: - Errors

public struct MathExpressionError: Error, Equatable, Sendable, LocalizedError {
    public let message: String
    /// Zero-based character offset in the original expression.
    public let position: Int

    public init(_ message: String, position: Int = 0) {
        self.message = message
        self.position = position
    }

    public var errorDescription: String? {
        guard position > 0 else { return message }
        return "\(message) (character \(position + 1))"
    }
}

// MARK: - Compiled expression

/// A parsed arithmetic expression in one variable, `x`, with optional named
/// parameters. Evaluation is numeric, which is all a plotter needs; the parser
/// still understands comparisons and `condition ? a : b`, so piecewise
/// functions such as `x < 0 ? -x : x` work naturally.
public struct MathExpression: Sendable {
    public let source: String
    /// Names that are not functions or built-in constants, excluding `x`.
    public let freeVariables: Set<String>
    let root: MathNode

    public init(_ source: String) throws {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MathExpressionError("Enter an expression", position: 0)
        }
        var lexer = MathLexer(trimmed)
        let tokens = try lexer.tokenize()
        var parser = MathParser(tokens: tokens)
        let root = try parser.parse()
        self.root = root
        self.source = trimmed
        self.freeVariables = Self.variables(in: root)
    }

    /// Evaluates with a value for `x` and any named parameters.
    public func evaluate(x: Double, parameters: [String: Double] = [:]) -> Double {
        MathEvaluator.evaluate(root, x: x, values: parameters)
    }

    /// Evaluates with a dictionary of values. `x` may live in the dictionary.
    public func evaluate(_ values: [String: Double]) -> Double {
        MathEvaluator.evaluate(root, x: nil, values: values)
    }

    private static func variables(in node: MathNode) -> Set<String> {
        switch node {
        case .number:
            return []
        case .variable(let name):
            return name == "x" ? [] : [name]
        case .unary(_, let child):
            return variables(in: child)
        case .binary(_, let left, let right):
            return variables(in: left).union(variables(in: right))
        case .call(_, let arguments):
            return arguments.reduce(into: Set<String>()) { result, argument in
                result.formUnion(variables(in: argument))
            }
        case .ternary(let condition, let then, let otherwise):
            return variables(in: condition)
                .union(variables(in: then))
                .union(variables(in: otherwise))
        }
    }
}

/// Compiling the same expression repeatedly while typing or drawing would be
/// wasteful, so successful parses and errors are memoized.
public enum MathExpressionCache {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var storage: [String: Result<MathExpression, MathExpressionError>] = [:]
    nonisolated(unsafe) private static var order: [String] = []

    public static func compiled(_ source: String) -> Result<MathExpression, MathExpressionError> {
        lock.lock()
        defer { lock.unlock() }
        if let cached = storage[source] {
            order.removeAll { $0 == source }
            order.append(source)
            return cached
        }

        let result: Result<MathExpression, MathExpressionError>
        do {
            result = .success(try MathExpression(source))
        } catch let error as MathExpressionError {
            result = .failure(error)
        } catch {
            result = .failure(MathExpressionError(error.localizedDescription, position: 0))
        }
        if storage.count >= 512, let oldest = order.first {
            storage.removeValue(forKey: oldest)
            order.removeFirst()
        }
        storage[source] = result
        order.append(source)
        return result
    }
}

// MARK: - Syntax tree

indirect enum MathNode: Sendable {
    case number(Double)
    case variable(String)
    case unary(String, MathNode)
    case binary(String, MathNode, MathNode)
    case call(String, [MathNode])
    case ternary(MathNode, MathNode, MathNode)
}

// MARK: - Tokens

private struct MathToken: Equatable {
    enum Kind: Equatable {
        case number(Double)
        case name(String)
        case symbol(String)
        case leftParen
        case rightParen
        case comma
        case question
        case colon
        case end
    }

    let kind: Kind
    let position: Int
}

// MARK: - Lexer

private struct MathLexer {
    private let characters: [Character]
    private var index = 0

    init(_ source: String) {
        characters = Array(source)
    }

    mutating func tokenize() throws -> [MathToken] {
        var tokens: [MathToken] = []
        while index < characters.count {
            let character = characters[index]
            if character.isWhitespace {
                index += 1
                continue
            }
            if character.isNumber || (character == "." && peek(1)?.isNumber == true) {
                tokens.append(try lexNumber())
                continue
            }
            if character.isLetter {
                tokens.append(lexName())
                continue
            }
            tokens.append(try lexSymbol())
        }
        tokens.append(MathToken(kind: .end, position: characters.count))
        return tokens
    }

    private func peek(_ offset: Int) -> Character? {
        let target = index + offset
        guard target >= 0, target < characters.count else { return nil }
        return characters[target]
    }

    private mutating func lexNumber() throws -> MathToken {
        let start = index
        var text = ""
        var seenDot = false

        while let character = peek(0) {
            if character.isNumber {
                text.append(character)
                index += 1
            } else if character == ".", !seenDot {
                seenDot = true
                text.append(character)
                index += 1
            } else {
                break
            }
        }

        // Scientific notation, but only when digits actually follow the `e`
        // so `2e` still means 2 × Euler's number.
        if let character = peek(0), character == "e" || character == "E" {
            var lookahead = 1
            if let sign = peek(lookahead), sign == "+" || sign == "-" {
                lookahead += 1
            }
            if let digit = peek(lookahead), digit.isNumber {
                text.append("e")
                index += 1
                if let sign = peek(0), sign == "+" || sign == "-" {
                    text.append(sign)
                    index += 1
                }
                while let digit = peek(0), digit.isNumber {
                    text.append(digit)
                    index += 1
                }
            }
        }

        guard let value = Double(text), value.isFinite else {
            throw MathExpressionError("Malformed number “\(text)”", position: start)
        }
        return MathToken(kind: .number(value), position: start)
    }

    private mutating func lexName() -> MathToken {
        let start = index
        var name = ""
        while let character = peek(0), character.isLetter {
            name.append(character)
            index += 1
        }
        return MathToken(kind: .name(name.lowercased()), position: start)
    }

    private mutating func lexSymbol() throws -> MathToken {
        let start = index
        let character = characters[index]

        func single(_ kind: MathToken.Kind) -> MathToken {
            index += 1
            return MathToken(kind: kind, position: start)
        }

        func pair(_ second: Character, _ symbol: String) -> MathToken? {
            guard peek(1) == second else { return nil }
            index += 2
            return MathToken(kind: .symbol(symbol), position: start)
        }

        switch character {
        case "+", "-", "*", "/", "^", "%":
            if character == "*", let token = pair("*", "^") { return token }
            return single(.symbol(String(character)))
        case "!":
            if let token = pair("=", "!=") { return token }
            return single(.symbol("!"))
        case "<":
            if let token = pair("=", "<=") { return token }
            return single(.symbol("<"))
        case ">":
            if let token = pair("=", ">=") { return token }
            return single(.symbol(">"))
        case "=":
            if let token = pair("=", "==") { return token }
            throw MathExpressionError("Use == to compare values", position: start)
        case "(":
            return single(.leftParen)
        case ")":
            return single(.rightParen)
        case "[":
            return single(.leftParen)
        case "]":
            return single(.rightParen)
        case ",":
            return single(.comma)
        case "?":
            return single(.question)
        case ":":
            return single(.colon)
        case "×", "·", "⋅":
            return single(.symbol("*"))
        case "÷":
            return single(.symbol("/"))
        case "−", "–":
            return single(.symbol("-"))
        case "≤":
            return single(.symbol("<="))
        case "≥":
            return single(.symbol(">="))
        case "≠":
            return single(.symbol("!="))
        default:
            throw MathExpressionError("Unexpected character “\(character)”", position: start)
        }
    }
}

// MARK: - Parser

private struct MathParser {
    private let tokens: [MathToken]
    private var index = 0

    init(tokens: [MathToken]) {
        self.tokens = tokens
    }

    mutating func parse() throws -> MathNode {
        let node = try parseTernary()
        guard case .end = peek.kind else {
            throw error("Unexpected \(describe(peek.kind))")
        }
        return node
    }

    private var peek: MathToken {
        tokens[min(index, tokens.count - 1)]
    }

    private func error(_ message: String) -> MathExpressionError {
        MathExpressionError(message, position: peek.position)
    }

    @discardableResult
    private mutating func advance() -> MathToken {
        let token = peek
        if index < tokens.count - 1 { index += 1 }
        return token
    }

    private mutating func match(_ symbol: String) -> Bool {
        if case .symbol(let value) = peek.kind, value == symbol {
            index += 1
            return true
        }
        return false
    }

    private mutating func parseTernary() throws -> MathNode {
        let condition = try parseComparison()
        guard case .question = peek.kind else { return condition }
        index += 1
        let then = try parseTernary()
        guard case .colon = peek.kind else {
            throw error("Expected “:” in a conditional")
        }
        index += 1
        let otherwise = try parseTernary()
        return .ternary(condition, then, otherwise)
    }

    private mutating func parseComparison() throws -> MathNode {
        var node = try parseAdditive()
        let comparisons = ["<", "<=", ">", ">=", "==", "!="]
        while case .symbol(let symbol) = peek.kind, comparisons.contains(symbol) {
            index += 1
            let right = try parseAdditive()
            node = .binary(symbol, node, right)
        }
        return node
    }

    private mutating func parseAdditive() throws -> MathNode {
        var node = try parseMultiplicative()
        while true {
            if match("+") {
                node = .binary("+", node, try parseMultiplicative())
            } else if match("-") {
                node = .binary("-", node, try parseMultiplicative())
            } else {
                return node
            }
        }
    }

    private mutating func parseMultiplicative() throws -> MathNode {
        var node = try parseUnary()
        while true {
            if match("*") {
                node = .binary("*", node, try parseUnary())
            } else if match("/") {
                node = .binary("/", node, try parseUnary())
            } else if match("%") {
                node = .binary("%", node, try parseUnary())
            } else if startsPrimary(peek.kind) {
                // Implicit multiplication: 2x, 3(x + 1), x sin(x).
                node = .binary("*", node, try parseUnary())
            } else {
                return node
            }
        }
    }

    private mutating func parseUnary() throws -> MathNode {
        if match("+") {
            return .unary("+", try parseUnary())
        }
        if match("-") {
            return .unary("-", try parseUnary())
        }
        return try parsePower()
    }

    private mutating func parsePower() throws -> MathNode {
        var node = try parsePrimary()
        while match("!") {
            node = .call("factorial", [node])
        }
        if match("^") {
            node = .binary("^", node, try parseUnary())
        }
        return node
    }

    private mutating func parsePrimary() throws -> MathNode {
        let token = peek
        switch token.kind {
        case .number(let value):
            index += 1
            return .number(value)

        case .name(let name):
            index += 1
            if case .leftParen = peek.kind {
                return try parseCall(name: name, position: token.position)
            }
            if MathFunctions.arity[name] != nil {
                throw MathExpressionError(
                    "\(name) needs parentheses, for example \(name)(x)",
                    position: token.position
                )
            }
            if let constant = MathConstants.values[name] {
                return .number(constant)
            }
            return .variable(name)

        case .leftParen:
            index += 1
            let node = try parseTernary()
            guard case .rightParen = peek.kind else {
                throw error("Expected “)”")
            }
            index += 1
            return node

        default:
            throw error("Expected a number, variable, or “(”")
        }
    }

    private mutating func parseCall(name: String, position: Int) throws -> MathNode {
        index += 1 // consume "("
        var arguments: [MathNode] = []

        if case .rightParen = peek.kind {
            index += 1
        } else {
            arguments.append(try parseTernary())
            while case .comma = peek.kind {
                index += 1
                arguments.append(try parseTernary())
            }
            guard case .rightParen = peek.kind else {
                throw error("Expected “)”")
            }
            index += 1
        }

        guard let arity = MathFunctions.arity[name] else {
            throw MathExpressionError("Unknown function “\(name)”", position: position)
        }
        guard arity.contains(arguments.count) else {
            let expected = arity.lowerBound == arity.upperBound
                ? "\(arity.lowerBound)"
                : "\(arity.lowerBound)–\(arity.upperBound)"
            throw MathExpressionError(
                "\(name) takes \(expected) argument\(arity.upperBound == 1 ? "" : "s")",
                position: position
            )
        }
        return .call(name, arguments)
    }

    private func startsPrimary(_ kind: MathToken.Kind) -> Bool {
        switch kind {
        case .number, .name, .leftParen:
            return true
        default:
            return false
        }
    }

    private func describe(_ kind: MathToken.Kind) -> String {
        switch kind {
        case .number(let value):
            return "number \(value)"
        case .name(let name):
            return "“\(name)”"
        case .symbol(let symbol):
            return "“\(symbol)”"
        case .leftParen:
            return "“(”"
        case .rightParen:
            return "“)”"
        case .comma:
            return "“,”"
        case .question:
            return "“?”"
        case .colon:
            return "“:”"
        case .end:
            return "the end of the expression"
        }
    }
}

// MARK: - Constants and functions

private enum MathConstants {
    static let values: [String: Double] = [
        "pi": .pi,
        "π": .pi,
        "e": M_E,
        "tau": 2 * .pi,
        "τ": 2 * .pi,
        "phi": (1 + 5.0.squareRoot()) / 2,
        "φ": (1 + 5.0.squareRoot()) / 2,
    ]
}

private enum MathFunctions {
    static let arity: [String: ClosedRange<Int>] = [
        "sin": 1...1, "cos": 1...1, "tan": 1...1,
        "asin": 1...1, "acos": 1...1, "atan": 1...1, "atan2": 2...2,
        "sinh": 1...1, "cosh": 1...1, "tanh": 1...1,
        "asinh": 1...1, "acosh": 1...1, "atanh": 1...1,
        "sec": 1...1, "csc": 1...1, "cot": 1...1,
        "ln": 1...1, "log": 1...2, "exp": 1...1,
        "sqrt": 1...1, "cbrt": 1...1, "root": 2...2,
        "abs": 1...1, "sign": 1...1,
        "floor": 1...1, "ceil": 1...1, "round": 1...1, "trunc": 1...1,
        "mod": 2...2, "pow": 2...2, "hypot": 2...2, "clamp": 3...3,
        "min": 1...16, "max": 1...16,
        "factorial": 1...1, "ncr": 2...2, "npr": 2...2,
        "if": 3...3,
    ]

    static func apply(_ name: String, _ args: [Double]) -> Double {
        switch name {
        case "sin": return sin(args[0])
        case "cos": return cos(args[0])
        case "tan": return tan(args[0])
        case "asin": return asin(args[0])
        case "acos": return acos(args[0])
        case "atan": return atan(args[0])
        case "atan2": return atan2(args[0], args[1])
        case "sinh": return sinh(args[0])
        case "cosh": return cosh(args[0])
        case "tanh": return tanh(args[0])
        case "asinh": return asinh(args[0])
        case "acosh": return acosh(args[0])
        case "atanh": return atanh(args[0])
        case "sec": return 1 / cos(args[0])
        case "csc": return 1 / sin(args[0])
        case "cot": return cos(args[0]) / sin(args[0])
        case "ln": return log(args[0])
        case "log":
            return args.count == 2 ? log(args[1]) / log(args[0]) : log10(args[0])
        case "exp": return exp(args[0])
        case "sqrt": return sqrt(args[0])
        case "cbrt": return cbrt(args[0])
        case "root":
            guard args[0] != 0 else { return .nan }
            let degree = args[0]
            let radicand = args[1]
            if radicand < 0 {
                // Odd roots of negative numbers are real; Foundation's pow
                // would return NaN.
                guard degree.rounded() == degree,
                      Int(degree) % 2 != 0 else { return .nan }
                return -pow(-radicand, 1 / degree)
            }
            return pow(radicand, 1 / degree)
        case "abs": return abs(args[0])
        case "sign": return args[0] == 0 ? 0 : (args[0] > 0 ? 1 : -1)
        case "floor": return floor(args[0])
        case "ceil": return ceil(args[0])
        case "round": return args[0].rounded()
        case "trunc": return args[0].rounded(.towardZero)
        case "mod": return fmod(args[0], args[1])
        case "pow": return pow(args[0], args[1])
        case "hypot": return hypot(args[0], args[1])
        case "clamp": return min(max(args[0], args[1]), args[2])
        case "min": return args.min() ?? .nan
        case "max": return args.max() ?? .nan
        case "factorial": return factorial(args[0])
        case "ncr":
            return factorial(args[0]) / (factorial(args[1]) * factorial(args[0] - args[1]))
        case "npr":
            return factorial(args[0]) / factorial(args[0] - args[1])
        default:
            return .nan
        }
    }

    private static func factorial(_ value: Double) -> Double {
        guard value >= 0, value <= 170, value.rounded() == value else { return .nan }
        var result = 1.0
        if value >= 2 {
            for index in 2...Int(value) {
                result *= Double(index)
            }
        }
        return result
    }
}

// MARK: - Evaluator

private enum MathEvaluator {
    static func evaluate(_ node: MathNode, x: Double?, values: [String: Double]) -> Double {
        switch node {
        case .number(let value):
            return value

        case .variable(let name):
            if name == "x", let x { return x }
            return values[name] ?? .nan

        case .unary(let operation, let child):
            let value = evaluate(child, x: x, values: values)
            return operation == "-" ? -value : value

        case .binary(let operation, let left, let right):
            let a = evaluate(left, x: x, values: values)
            let b = evaluate(right, x: x, values: values)
            switch operation {
            case "+": return a + b
            case "-": return a - b
            case "*": return a * b
            case "/": return a / b
            case "%": return fmod(a, b)
            case "^": return pow(a, b)
            case "<": return a < b ? 1 : 0
            case "<=": return a <= b ? 1 : 0
            case ">": return a > b ? 1 : 0
            case ">=": return a >= b ? 1 : 0
            case "==": return a == b ? 1 : 0
            case "!=": return a != b ? 1 : 0
            default: return .nan
            }

        case .call(let name, let arguments):
            // `if` short-circuits so the unused branch may be undefined.
            if name == "if" {
                let condition = evaluate(arguments[0], x: x, values: values)
                guard condition.isFinite else { return .nan }
                return condition != 0
                    ? evaluate(arguments[1], x: x, values: values)
                    : evaluate(arguments[2], x: x, values: values)
            }
            return MathFunctions.apply(
                name,
                arguments.map { evaluate($0, x: x, values: values) }
            )

        case .ternary(let condition, let then, let otherwise):
            let value = evaluate(condition, x: x, values: values)
            guard value.isFinite else { return .nan }
            return value != 0
                ? evaluate(then, x: x, values: values)
                : evaluate(otherwise, x: x, values: values)
        }
    }
}
