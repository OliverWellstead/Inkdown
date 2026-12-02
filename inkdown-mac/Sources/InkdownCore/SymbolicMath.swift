import Foundation

// MARK: - Symbolic calculus

public enum SymbolicMathError: Error, Equatable, Sendable, LocalizedError {
    case invalid(String)
    case unsupported(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): message
        case .unsupported(let message): message
        }
    }
}

public enum SymbolicMath {
    public static func simplify(_ source: String) throws -> String {
        let expression = try MathExpression(source)
        return format(simplify(expression.root))
    }

    public static func differentiate(_ source: String, withRespectTo variable: String = "x") throws -> String {
        let expression = try MathExpression(source)
        try ensureDifferentiable(expression.root, variable: variable)
        let derivative = differentiate(expression.root, variable: variable)
        return format(simplify(derivative))
    }

    /// The derivative switch intentionally implements a small, exact rule set.
    /// Refuse unsupported functions and conditionals instead of returning 0,
    /// which looked like a valid answer.
    private static func ensureDifferentiable(_ node: MathNode, variable: String) throws {
        switch node {
        case .number, .variable:
            return
        case .unary(_, let child):
            try ensureDifferentiable(child, variable: variable)
        case .binary(_, let left, let right):
            try ensureDifferentiable(left, variable: variable)
            try ensureDifferentiable(right, variable: variable)
        case .call(let name, let arguments):
            let supported: Set<String> = [
                "sin", "cos", "tan", "ln", "exp", "sqrt", "abs",
                "asin", "acos", "atan", "sinh", "cosh",
            ]
            guard supported.contains(name), arguments.count == 1 else {
                throw SymbolicMathError.unsupported(
                    "No derivative is available for \(name)(…)"
                )
            }
            try ensureDifferentiable(arguments[0], variable: variable)
        case .ternary:
            throw SymbolicMathError.unsupported(
                "No derivative is available for a conditional expression"
            )
        }
    }

    public static func integrate(_ source: String, withRespectTo variable: String = "x") throws -> String {
        let expression = try MathExpression(source)
        guard let integral = integrate(expression.root, variable: variable) else {
            throw SymbolicMathError.unsupported("No elementary antiderivative is available for this expression")
        }
        return format(simplify(integral))
    }

    /// Rearranges a linear equation so the requested variable is alone on the
    /// left. Nonlinear equations report an explicit error rather than guessing.
    public static func rearrange(_ equation: String, for variable: String) throws -> String {
        let linear = try LinearEquation(equation: equation, variable: variable)
        guard abs(linear.coefficient) > 1e-12 else {
            throw SymbolicMathError.invalid("The equation does not determine \(variable)")
        }
        return "\(variable) = \(formatNumber(-linear.constant / linear.coefficient))"
    }

    // MARK: Differentiation

    private static func differentiate(_ node: MathNode, variable: String) -> MathNode {
        switch node {
        case .number:
            return .number(0)
        case .variable(let name):
            return .number(name == variable ? 1 : 0)
        case .unary(let operation, let child):
            return .unary(operation, differentiate(child, variable: variable))
        case .binary("+", let left, let right):
            return .binary("+", differentiate(left, variable: variable), differentiate(right, variable: variable))
        case .binary("-", let left, let right):
            return .binary("-", differentiate(left, variable: variable), differentiate(right, variable: variable))
        case .binary("*", let left, let right):
            return .binary(
                "+",
                .binary("*", differentiate(left, variable: variable), right),
                .binary("*", left, differentiate(right, variable: variable))
            )
        case .binary("/", let left, let right):
            return .binary(
                "/",
                .binary(
                    "-",
                    .binary("*", differentiate(left, variable: variable), right),
                    .binary("*", left, differentiate(right, variable: variable))
                ),
                .binary("^", right, .number(2))
            )
        case .binary("^", let base, .number(let exponent)):
            return .binary(
                "*",
                .binary(
                    "*",
                    .number(exponent),
                    .binary("^", base, .number(exponent - 1))
                ),
                differentiate(base, variable: variable)
            )
        case .binary("^", let base, let exponent):
            // d(u^v) = u^v (v' ln u + v u'/u)
            return .binary(
                "*",
                .binary("^", base, exponent),
                .binary(
                    "+",
                    .binary("*", differentiate(exponent, variable: variable), .call("ln", [base])),
                    .binary("*", exponent, .binary("/", differentiate(base, variable: variable), base))
                )
            )
        case .call(let name, let arguments):
            guard let argument = arguments.first else { return .number(0) }
            let inner = differentiate(argument, variable: variable)
            switch name {
            case "sin":
                return .binary("*", .call("cos", [argument]), inner)
            case "cos":
                return .unary("-", .binary("*", .call("sin", [argument]), inner))
            case "tan":
                return .binary("*", .binary("^", .call("sec", [argument]), .number(2)), inner)
            case "ln":
                return .binary("/", inner, argument)
            case "exp":
                return .binary("*", .call("exp", [argument]), inner)
            case "sqrt":
                return .binary("/", inner, .binary("*", .number(2), .call("sqrt", [argument])))
            case "abs":
                return .binary("*", .call("sign", [argument]), inner)
            case "asin":
                return .binary("/", inner, .call("sqrt", [.binary("-", .number(1), .binary("^", argument, .number(2)))]))
            case "acos":
                return .unary("-", .binary("/", inner, .call("sqrt", [.binary("-", .number(1), .binary("^", argument, .number(2)))])))
            case "atan":
                return .binary("/", inner, .binary("+", .number(1), .binary("^", argument, .number(2))))
            case "sinh":
                return .binary("*", .call("cosh", [argument]), inner)
            case "cosh":
                return .binary("*", .call("sinh", [argument]), inner)
            default:
                return .number(0)
            }
        case .ternary:
            return .number(0)
        default:
            return .number(0)
        }
    }

    // MARK: Integration

    private static func integrate(_ node: MathNode, variable: String) -> MathNode? {
        switch node {
        case .number(let value):
            return .binary("*", .number(value), .variable(variable))
        case .variable(let name):
            if name == variable {
                return .binary("/", .binary("^", .variable(variable), .number(2)), .number(2))
            }
            return .binary("*", .variable(name), .variable(variable))
        case .unary("-", let child):
            return integrate(child, variable: variable).map { .unary("-", $0) }
        case .unary("+", let child):
            return integrate(child, variable: variable)
        case .unary(_, let child):
            return integrate(child, variable: variable)
        case .binary("+", let left, let right):
            guard let leftIntegral = integrate(left, variable: variable),
                  let rightIntegral = integrate(right, variable: variable) else { return nil }
            return .binary("+", leftIntegral, rightIntegral)
        case .binary("-", let left, let right):
            guard let leftIntegral = integrate(left, variable: variable),
                  let rightIntegral = integrate(right, variable: variable) else { return nil }
            return .binary("-", leftIntegral, rightIntegral)
        case .binary("*", let left, let right):
            if isConstant(left, variable: variable), let rightIntegral = integrate(right, variable: variable) {
                return .binary("*", left, rightIntegral)
            }
            if isConstant(right, variable: variable), let leftIntegral = integrate(left, variable: variable) {
                return .binary("*", right, leftIntegral)
            }
            return nil
        case .binary("/", let numerator, let denominator):
            if isOne(numerator), isVariable(denominator, variable: variable) {
                return .call("ln", [.call("abs", [.variable(variable)])])
            }
            if isConstant(numerator, variable: variable), isConstant(denominator, variable: variable) {
                return .binary("*", .binary("/", numerator, denominator), .variable(variable))
            }
            return nil
        case .binary("^", let base, let exponent):
            guard isVariable(base, variable: variable), case .number(let power) = exponent else { return nil }
            if abs(power + 1) < 1e-12 {
                return .call("ln", [.call("abs", [base])])
            }
            return .binary(
                "/",
                .binary("^", base, .number(power + 1)),
                .number(power + 1)
            )
        case .call(let name, let arguments):
            guard let argument = arguments.first,
                  let linear = linearParts(argument, variable: variable) else { return nil }
            let coefficient = linear.coefficient
            guard abs(coefficient) > 1e-12 else { return nil }
            switch name {
            case "sin":
                return .unary("-", .binary("/", .call("cos", [argument]), .number(coefficient)))
            case "cos":
                return .binary("/", .call("sin", [argument]), .number(coefficient))
            case "exp":
                return .binary("/", .call("exp", [argument]), .number(coefficient))
            case "sec":
                return .binary("/", .call("tan", [argument]), .number(coefficient))
            case "sinh":
                return .binary("/", .call("cosh", [argument]), .number(coefficient))
            case "cosh":
                return .binary("/", .call("sinh", [argument]), .number(coefficient))
            default:
                return nil
            }
        case .binary, .ternary:
            return nil
        }
    }

    private static func isConstant(_ node: MathNode, variable: String) -> Bool {
        switch node {
        case .number:
            return true
        case .variable(let name):
            return name != variable
        case .unary(_, let child):
            return isConstant(child, variable: variable)
        case .binary(_, let left, let right):
            return isConstant(left, variable: variable) && isConstant(right, variable: variable)
        case .call(_, let arguments):
            return arguments.allSatisfy { isConstant($0, variable: variable) }
        case .ternary(let condition, let then, let otherwise):
            return isConstant(condition, variable: variable)
                && isConstant(then, variable: variable)
                && isConstant(otherwise, variable: variable)
        }
    }

    private static func isVariable(_ node: MathNode, variable: String) -> Bool {
        if case .variable(let name) = node { return name == variable }
        return false
    }

    private static func isOne(_ node: MathNode) -> Bool {
        if case .number(let value) = node { return abs(value - 1) < 1e-12 }
        return false
    }

    /// Structural linearity check: only a constant, a variable, sums, and
    /// multiplication/division by numeric constants are accepted. Sampling two
    /// points used to treat `sin(x^2)` as if its argument were linear.
    private static func linearParts(
        _ node: MathNode,
        variable: String
    ) -> (coefficient: Double, constant: Double)? {
        switch node {
        case .number(let value):
            return (0, value)
        case .variable(let name):
            return name == variable ? (1, 0) : (0, 0)
        case .unary("+", let child):
            return linearParts(child, variable: variable)
        case .unary("-", let child):
            guard let parts = linearParts(child, variable: variable) else { return nil }
            return (-parts.coefficient, -parts.constant)
        case .unary:
            return nil
        case .binary("+", let left, let right):
            guard let lhs = linearParts(left, variable: variable),
                  let rhs = linearParts(right, variable: variable) else { return nil }
            return (lhs.coefficient + rhs.coefficient, lhs.constant + rhs.constant)
        case .binary("-", let left, let right):
            guard let lhs = linearParts(left, variable: variable),
                  let rhs = linearParts(right, variable: variable) else { return nil }
            return (lhs.coefficient - rhs.coefficient, lhs.constant - rhs.constant)
        case .binary("*", let left, let right):
            if case .number(let value) = left,
               let rhs = linearParts(right, variable: variable) {
                return (value * rhs.coefficient, value * rhs.constant)
            }
            if case .number(let value) = right,
               let lhs = linearParts(left, variable: variable) {
                return (value * lhs.coefficient, value * lhs.constant)
            }
            return nil
        case .binary("/", let left, let right):
            guard case .number(let value) = right, abs(value) > 1e-15,
                  let lhs = linearParts(left, variable: variable) else { return nil }
            return (lhs.coefficient / value, lhs.constant / value)
        case .binary("^", let base, let exponent):
            if case .number(let value) = exponent {
                if abs(value) < 1e-15 { return (0, 1) }
                if abs(value - 1) < 1e-15 { return linearParts(base, variable: variable) }
            }
            return nil
        case .call, .ternary, .binary:
            return nil
        }
    }

    private static func evaluate(_ node: MathNode, values: [String: Double]) -> Double? {
        let value = MathEvaluatorForSymbolic.evaluate(node, values: values)
        return value.isFinite ? value : nil
    }

    // MARK: Simplification

    private static func simplify(_ node: MathNode) -> MathNode {
        switch node {
        case .number, .variable:
            return node
        case .unary(let operation, let child):
            let child = simplify(child)
            if case .number(let value) = child {
                return .number(operation == "-" ? -value : value)
            }
            if operation == "+" { return child }
            if case .unary("-", let inner) = child { return inner }
            return .unary(operation, child)
        case .binary(let operation, let leftNode, let rightNode):
            let left = simplify(leftNode)
            let right = simplify(rightNode)
            if case .number(let a) = left, case .number(let b) = right {
                switch operation {
                case "+": return .number(a + b)
                case "-": return .number(a - b)
                case "*": return .number(a * b)
                case "/" where abs(b) > 1e-15: return .number(a / b)
                case "^" where abs(b) < 64: return .number(pow(a, b))
                default: break
                }
            }
            switch operation {
            case "+":
                if isZero(left) { return right }
                if isZero(right) { return left }
            case "-":
                if isZero(right) { return left }
                if isZero(left) {
                    return simplify(.unary("-", right))
                }
            case "*":
                if isZero(left) || isZero(right) { return .number(0) }
                if isOne(left) { return right }
                if isOne(right) { return left }
                if isMinusOne(left) { return simplify(.unary("-", right)) }
                if isMinusOne(right) { return simplify(.unary("-", left)) }
            case "/":
                if isZero(left) { return .number(0) }
                if isOne(right) { return left }
            case "^":
                if isZero(right) { return .number(1) }
                if isOne(right) { return left }
            default:
                break
            }
            return .binary(operation, left, right)
        case .call(let name, let arguments):
            let simplified = arguments.map(simplify)
            if simplified.allSatisfy({ if case .number = $0 { return true }; return false }) {
                let values = simplified.compactMap { node -> Double? in
                    if case .number(let value) = node { return value }
                    return nil
                }
                let result = MathFunctionsForSymbolic.apply(name, values)
                if result.isFinite { return .number(result) }
            }
            return .call(name, simplified)
        case .ternary(let condition, let then, let otherwise):
            let condition = simplify(condition)
            if case .number(let value) = condition {
                return value == 0 ? simplify(otherwise) : simplify(then)
            }
            return .ternary(condition, simplify(then), simplify(otherwise))
        }
    }

    private static func isZero(_ node: MathNode) -> Bool {
        if case .number(let value) = node { return abs(value) < 1e-15 }
        return false
    }

    private static func isMinusOne(_ node: MathNode) -> Bool {
        if case .number(let value) = node { return abs(value + 1) < 1e-15 }
        return false
    }

    // MARK: Formatting

    private static func formatNumber(_ value: Double) -> String {
        if value.isNaN { return "nan" }
        if value.isInfinite { return value > 0 ? "∞" : "-∞" }
        if abs(value - value.rounded()) < 1e-10, abs(value) < 1e15 {
            return String(Int(value.rounded()))
        }
        return String(format: "%.6g", value)
    }

    private static func format(_ node: MathNode, parentPrecedence: Int = 0) -> String {
        switch node {
        case .number(let value):
            let text = formatNumber(value)
            return value < 0 && parentPrecedence > 1 ? "(\(text))" : text
        case .variable(let name):
            return name
        case .unary(let operation, let child):
            let inner = format(child, parentPrecedence: 3)
            let text = "\(operation)\(inner)"
            return parentPrecedence > 2 ? "(\(text))" : text
        case .binary(let operation, let left, let right):
            let precedence: Int
            switch operation {
            case "+", "-": precedence = 1
            case "*", "/": precedence = 2
            case "^": precedence = 4
            default: precedence = 1
            }
            let leftText = format(left, parentPrecedence: precedence)
            // `-`, `/`, and `%` are left-associative, so an equal-precedence
            // right operand must be parenthesised to round-trip the AST.
            let rightParentPrecedence = ["-", "/", "%"].contains(operation)
                ? precedence + 1
                : precedence
            let rightText = format(right, parentPrecedence: rightParentPrecedence)
            let text = "\(leftText) \(operation) \(rightText)"
            return precedence < parentPrecedence ? "(\(text))" : text
        case .call(let name, let arguments):
            return "\(name)(\(arguments.map { format($0) }.joined(separator: ", ")))"
        case .ternary(let condition, let then, let otherwise):
            let text = "\(format(condition)) ? \(format(then)) : \(format(otherwise))"
            return parentPrecedence > 0 ? "(\(text))" : text
        }
    }
}

// MARK: - AST evaluation helpers

private enum MathEvaluatorForSymbolic {
    static func evaluate(_ node: MathNode, values: [String: Double]) -> Double {
        switch node {
        case .number(let value):
            return value
        case .variable(let name):
            return values[name] ?? .nan
        case .unary(let operation, let child):
            let value = evaluate(child, values: values)
            return operation == "-" ? -value : value
        case .binary(let operation, let left, let right):
            let a = evaluate(left, values: values)
            let b = evaluate(right, values: values)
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
            return MathFunctionsForSymbolic.apply(name, arguments.map { evaluate($0, values: values) })
        case .ternary(let condition, let then, let otherwise):
            let value = evaluate(condition, values: values)
            return value == 0 ? evaluate(otherwise, values: values) : evaluate(then, values: values)
        }
    }
}

private enum MathFunctionsForSymbolic {
    static func apply(_ name: String, _ arguments: [Double]) -> Double {
        switch name {
        case "sin": return sin(arguments[0])
        case "cos": return cos(arguments[0])
        case "tan": return tan(arguments[0])
        case "asin": return asin(arguments[0])
        case "acos": return acos(arguments[0])
        case "atan": return atan(arguments[0])
        case "sinh": return sinh(arguments[0])
        case "cosh": return cosh(arguments[0])
        case "tanh": return tanh(arguments[0])
        case "sec": return 1 / cos(arguments[0])
        case "csc": return 1 / sin(arguments[0])
        case "cot": return cos(arguments[0]) / sin(arguments[0])
        case "ln": return log(arguments[0])
        case "log":
            return arguments.count == 2 ? log(arguments[1]) / log(arguments[0]) : log10(arguments[0])
        case "exp": return exp(arguments[0])
        case "sqrt": return sqrt(arguments[0])
        case "cbrt": return cbrt(arguments[0])
        case "abs": return abs(arguments[0])
        case "sign": return arguments[0] == 0 ? 0 : (arguments[0] > 0 ? 1 : -1)
        case "floor": return floor(arguments[0])
        case "ceil": return ceil(arguments[0])
        case "round": return arguments[0].rounded()
        case "pow": return pow(arguments[0], arguments[1])
        case "hypot": return hypot(arguments[0], arguments[1])
        case "min": return arguments.min() ?? .nan
        case "max": return arguments.max() ?? .nan
        default: return .nan
        }
    }
}

// MARK: - Linear systems

public enum LinearSystemSolver {
    /// Solves equations such as `2x + 3y = 8` for the variables they contain.
    public static func solve(_ equations: [String], variables: [String]? = nil) -> [String: Double]? {
        let parsed = equations.compactMap { equation -> (left: MathExpression, right: MathExpression)? in
            let parts = equation.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2,
                  case .success(let left) = MathExpressionCache.compiled(parts[0]),
                  case .success(let right) = MathExpressionCache.compiled(parts[1]) else { return nil }
            return (left, right)
        }
        guard parsed.count == equations.count, !parsed.isEmpty else { return nil }

        let names = variables ?? inferredVariables(equations)
        guard !names.isEmpty, parsed.count == names.count else { return nil }

        func residual(_ index: Int, _ values: [String: Double]) -> Double {
            let pair = parsed[index]
            return pair.left.evaluate(values) - pair.right.evaluate(values)
        }

        var zero = [String: Double]()
        for name in names { zero[name] = 0 }
        var matrix = Array(repeating: Array(repeating: 0.0, count: names.count), count: names.count)
        var rhs = Array(repeating: 0.0, count: names.count)
        for row in parsed.indices {
            let constant = residual(row, zero)
            guard constant.isFinite else { return nil }
            rhs[row] = -constant
            for column in names.indices {
                var unit = zero
                unit[names[column]] = 1
                let value = residual(row, unit)
                guard value.isFinite else { return nil }
                matrix[row][column] = value - constant
                // Verify linearity by checking the midpoint.
                var doubled = zero
                doubled[names[column]] = 2
                let doubleValue = residual(row, doubled)
                guard abs(doubleValue - (constant + 2 * matrix[row][column])) < 1e-7 else { return nil }
            }
        }
        return GaussianElimination.solve(matrix: matrix, rhs: rhs, names: names)
    }

    private static func inferredVariables(_ equations: [String]) -> [String] {
        let reserved: Set<String> = ["sin", "cos", "tan", "ln", "log", "exp", "sqrt", "abs", "pi", "e"]
        var names = Set<String>()
        for equation in equations {
            for part in equation.split(separator: "=") {
                guard case .success(let expression) = MathExpressionCache.compiled(String(part)) else { continue }
                for name in expression.freeVariables where !reserved.contains(name) {
                    names.insert(name)
                }
                if containsStandaloneX(String(part)) { names.insert("x") }
            }
        }
        return names.sorted()
    }

    private static func containsStandaloneX(_ source: String) -> Bool {
        let pattern = "(?<![A-Za-z])x(?![A-Za-z])"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        return regex.firstMatch(in: source, range: NSRange(source.startIndex..<source.endIndex, in: source)) != nil
    }
}

private struct LinearEquation {
    let coefficient: Double
    let constant: Double

    init(equation: String, variable: String) throws {
        let parts = equation.split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              case .success(let left) = MathExpressionCache.compiled(parts[0]),
              case .success(let right) = MathExpressionCache.compiled(parts[1]) else {
            throw SymbolicMathError.invalid("Enter an equation with one equals sign")
        }
        func f(_ value: Double) -> Double {
            var values = [String: Double]()
            values[variable] = value
            return left.evaluate(values) - right.evaluate(values)
        }
        let atZero = f(0)
        let atOne = f(1)
        guard atZero.isFinite, atOne.isFinite else {
            throw SymbolicMathError.invalid("The equation is not defined for \(variable)")
        }
        constant = atZero
        coefficient = atOne - atZero
        let atTwo = f(2)
        guard abs(atTwo - (atZero + 2 * coefficient)) < 1e-7 else {
            throw SymbolicMathError.unsupported("Only linear equations can be rearranged")
        }
    }
}

// MARK: - Numerical solving

public enum NumericalSolver {
    public static func roots(
        of source: String,
        in range: ClosedRange<Double>,
        samples: Int = 800
    ) -> [Double] {
        guard case .success(let expression) = MathExpressionCache.compiled(source) else { return [] }
        let count = max(16, samples)
        var roots: [Double] = []
        var previousX = range.lowerBound
        var previousY = expression.evaluate(x: previousX)
        for step in 1...count {
            let fraction = Double(step) / Double(count)
            let x = range.lowerBound + (range.upperBound - range.lowerBound) * fraction
            let y = expression.evaluate(x: x)
            if previousY.isFinite, y.isFinite, previousY * y < 0 {
                if let root = bisect({ expression.evaluate(x: $0) }, lower: previousX, upper: x) {
                    if !roots.contains(where: { abs($0 - root) < 1e-7 }) { roots.append(root) }
                }
            }
            if abs(y) < 1e-10, !roots.contains(where: { abs($0 - x) < 1e-7 }) {
                roots.append(x)
            }
            previousX = x
            previousY = y
        }
        return roots.sorted()
    }

    public static func newton(
        of source: String,
        startingAt start: Double = 1,
        tolerance: Double = 1e-10,
        iterations: Int = 60
    ) -> Double? {
        guard case .success(let expression) = MathExpressionCache.compiled(source) else { return nil }
        var x = start
        for _ in 0..<iterations {
            let y = expression.evaluate(x: x)
            let step = max(1e-6, abs(x) * 1e-5)
            let derivative = (expression.evaluate(x: x + step) - expression.evaluate(x: x - step)) / (2 * step)
            guard y.isFinite, derivative.isFinite, abs(derivative) > 1e-14 else { return nil }
            let next = x - y / derivative
            guard next.isFinite else { return nil }
            if abs(next - x) < tolerance { return next }
            x = next
        }
        return nil
    }

    private static func bisect(
        _ function: (Double) -> Double,
        lower: Double,
        upper: Double,
        iterations: Int = 80
    ) -> Double? {
        var low = lower
        var high = upper
        var lowValue = function(low)
        guard lowValue.isFinite else { return nil }
        for _ in 0..<iterations {
            let middle = (low + high) / 2
            let middleValue = function(middle)
            guard middleValue.isFinite else { return nil }
            if abs(middleValue) < 1e-13 { return middle }
            if (lowValue < 0 && middleValue > 0) || (lowValue > 0 && middleValue < 0) {
                high = middle
            } else {
                low = middle
                lowValue = middleValue
            }
        }
        return (low + high) / 2
    }
}

// MARK: - Units and dimensional analysis

public struct UnitDimension: Codable, Equatable, Hashable, Sendable {
    public var length: Int
    public var mass: Int
    public var time: Int
    public var current: Int
    public var temperature: Int
    public var amount: Int
    public var luminosity: Int

    public init(
        length: Int = 0,
        mass: Int = 0,
        time: Int = 0,
        current: Int = 0,
        temperature: Int = 0,
        amount: Int = 0,
        luminosity: Int = 0
    ) {
        self.length = length
        self.mass = mass
        self.time = time
        self.current = current
        self.temperature = temperature
        self.amount = amount
        self.luminosity = luminosity
    }

    public static let dimensionless = UnitDimension()

    public static func * (lhs: UnitDimension, rhs: UnitDimension) -> UnitDimension {
        UnitDimension(
            length: lhs.length + rhs.length,
            mass: lhs.mass + rhs.mass,
            time: lhs.time + rhs.time,
            current: lhs.current + rhs.current,
            temperature: lhs.temperature + rhs.temperature,
            amount: lhs.amount + rhs.amount,
            luminosity: lhs.luminosity + rhs.luminosity
        )
    }

    public static func / (lhs: UnitDimension, rhs: UnitDimension) -> UnitDimension {
        lhs * UnitDimension(
            length: -rhs.length,
            mass: -rhs.mass,
            time: -rhs.time,
            current: -rhs.current,
            temperature: -rhs.temperature,
            amount: -rhs.amount,
            luminosity: -rhs.luminosity
        )
    }

    public func pow(_ exponent: Int) -> UnitDimension {
        UnitDimension(
            length: length * exponent,
            mass: mass * exponent,
            time: time * exponent,
            current: current * exponent,
            temperature: temperature * exponent,
            amount: amount * exponent,
            luminosity: luminosity * exponent
        )
    }

    public var symbol: String {
        let parts: [(String, Int)] = [
            ("m", length), ("kg", mass), ("s", time), ("A", current),
            ("K", temperature), ("mol", amount), ("cd", luminosity),
        ]
        let positive = parts.filter { $0.1 > 0 }.map { $0.1 == 1 ? $0.0 : "\($0.0)^\($0.1)" }
        let negative = parts.filter { $0.1 < 0 }.map { "\($0.0)^\(-$0.1)" }
        if positive.isEmpty && negative.isEmpty { return "dimensionless" }
        return (positive + negative.map { "1/\($0)" }).joined(separator: "·")
    }
}

public struct UnitValue: Codable, Equatable, Sendable {
    /// The value is expressed in `unit`; this is how many base units one
    /// `unit` contains. Parsed compound units store their computed factor.
    public var value: Double
    public var unit: String
    public var dimension: UnitDimension
    public var factorToBase: Double

    public init(
        value: Double,
        unit: String,
        dimension: UnitDimension,
        factorToBase: Double? = nil
    ) {
        self.value = value
        self.unit = unit
        self.dimension = dimension
        self.factorToBase = factorToBase
            ?? UnitCatalog.definition(for: unit)?.factor
            ?? 1
    }

    public func converted(to target: String) -> UnitValue? {
        guard let definition = UnitCatalog.definition(for: target),
              definition.dimension == dimension else { return nil }
        let baseValue = value * factorToBase
        return UnitValue(
            value: baseValue / definition.factor,
            unit: target,
            dimension: dimension,
            factorToBase: definition.factor
        )
    }

    public static func + (lhs: UnitValue, rhs: UnitValue) -> UnitValue? {
        guard lhs.dimension == rhs.dimension else { return nil }
        let rhsInLHS = rhs.value * rhs.factorToBase / lhs.factorToBase
        return UnitValue(
            value: lhs.value + rhsInLHS,
            unit: lhs.unit,
            dimension: lhs.dimension,
            factorToBase: lhs.factorToBase
        )
    }

    public static func * (lhs: UnitValue, rhs: UnitValue) -> UnitValue {
        UnitValue(
            value: lhs.value * rhs.value,
            unit: "\(lhs.unit)·\(rhs.unit)",
            dimension: lhs.dimension * rhs.dimension,
            factorToBase: lhs.factorToBase * rhs.factorToBase
        )
    }

    public static func / (lhs: UnitValue, rhs: UnitValue) -> UnitValue {
        UnitValue(
            value: lhs.value / rhs.value,
            unit: "\(lhs.unit)/\(rhs.unit)",
            dimension: lhs.dimension / rhs.dimension,
            factorToBase: lhs.factorToBase / rhs.factorToBase
        )
    }
}

public enum UnitCatalog {
    public struct Definition: Sendable {
        public let factor: Double
        public let dimension: UnitDimension
        public init(factor: Double, dimension: UnitDimension) {
            self.factor = factor
            self.dimension = dimension
        }
    }

    public static let units: [String: Definition] = {
        let length = UnitDimension(length: 1)
        let time = UnitDimension(time: 1)
        let mass = UnitDimension(mass: 1)
        let current = UnitDimension(current: 1)
        let temperature = UnitDimension(temperature: 1)
        let amount = UnitDimension(amount: 1)
        let luminosity = UnitDimension(luminosity: 1)
        let force = mass * length / time.pow(2)
        let energy = force * length
        let power = energy / time
        let pressure = force / length.pow(2)
        let charge = current * time
        let voltage = power / current
        let resistance = voltage / current
        let frequency = UnitDimension(time: -1)
        let volume = length.pow(3)
        return [
            "m": Definition(factor: 1, dimension: length),
            "km": Definition(factor: 1000, dimension: length),
            "cm": Definition(factor: 0.01, dimension: length),
            "mm": Definition(factor: 0.001, dimension: length),
            "mi": Definition(factor: 1609.344, dimension: length),
            "ft": Definition(factor: 0.3048, dimension: length),
            "in": Definition(factor: 0.0254, dimension: length),
            "s": Definition(factor: 1, dimension: time),
            "ms": Definition(factor: 0.001, dimension: time),
            "min": Definition(factor: 60, dimension: time),
            "h": Definition(factor: 3600, dimension: time),
            "kg": Definition(factor: 1, dimension: mass),
            "g": Definition(factor: 0.001, dimension: mass),
            "N": Definition(factor: 1, dimension: force),
            "J": Definition(factor: 1, dimension: energy),
            "W": Definition(factor: 1, dimension: power),
            "Pa": Definition(factor: 1, dimension: pressure),
            "Hz": Definition(factor: 1, dimension: frequency),
            "C": Definition(factor: 1, dimension: charge),
            "V": Definition(factor: 1, dimension: voltage),
            "ohm": Definition(factor: 1, dimension: resistance),
            "Ω": Definition(factor: 1, dimension: resistance),
            "K": Definition(factor: 1, dimension: temperature),
            "mol": Definition(factor: 1, dimension: amount),
            "cd": Definition(factor: 1, dimension: luminosity),
            "L": Definition(factor: 0.001, dimension: volume),
        ]
    }()

    /// Parses a simple or compound unit such as `m`, `km/h`, or `m/s^2`.
    public static func definition(for unit: String) -> Definition? {
        let trimmed = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var dimension = UnitDimension.dimensionless
        var factor = 1.0
        var first = true
        for token in trimmed.split(separator: "/") {
            let pieces = token.split(separator: "*").map(String.init)
            for piece in pieces {
                let exponentParts = piece.split(separator: "^").map(String.init)
                guard let name = exponentParts.first,
                      let definition = units[name] ?? units[name.lowercased()] else { return nil }
                let exponent = exponentParts.count > 1 ? Int(exponentParts[1]) ?? 1 : 1
                let signed = first ? exponent : -exponent
                factor *= pow(definition.factor, Double(signed))
                dimension = dimension * definition.dimension.pow(signed)
                first = false
            }
        }
        return Definition(factor: factor, dimension: dimension)
    }

    /// Parses forms such as `9.81 m/s^2`, `60 km/h`, or `25 N`.
    public static func parse(_ source: String) -> UnitValue? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2, let value = Double(parts[0]) else { return nil }
        let unit = parts[1].trimmingCharacters(in: .whitespaces)
        guard let definition = definition(for: unit) else { return nil }
        return UnitValue(
            value: value,
            unit: unit,
            dimension: definition.dimension,
            factorToBase: definition.factor
        )
    }
}

// MARK: - Matrices and vectors

public struct MathVector: Codable, Equatable, Sendable {
    public var values: [Double]
    public init(_ values: [Double]) { self.values = values }

    public var magnitude: Double { sqrt(values.reduce(0) { $0 + $1 * $1 }) }
    public func dot(_ other: MathVector) -> Double? {
        guard values.count == other.values.count else { return nil }
        return zip(values, other.values).reduce(0) { $0 + $1.0 * $1.1 }
    }
    public func cross(_ other: MathVector) -> MathVector? {
        guard values.count == 3, other.values.count == 3 else { return nil }
        return MathVector([
            values[1] * other.values[2] - values[2] * other.values[1],
            values[2] * other.values[0] - values[0] * other.values[2],
            values[0] * other.values[1] - values[1] * other.values[0],
        ])
    }
    public var normalized: MathVector? {
        let length = magnitude
        guard length > 1e-15 else { return nil }
        return MathVector(values.map { $0 / length })
    }
    public static func + (lhs: MathVector, rhs: MathVector) -> MathVector? {
        guard lhs.values.count == rhs.values.count else { return nil }
        return MathVector(zip(lhs.values, rhs.values).map { $0 + $1 })
    }
    public static func - (lhs: MathVector, rhs: MathVector) -> MathVector? {
        guard lhs.values.count == rhs.values.count else { return nil }
        return MathVector(zip(lhs.values, rhs.values).map { $0 - $1 })
    }
    public static func * (lhs: MathVector, rhs: Double) -> MathVector {
        MathVector(lhs.values.map { $0 * rhs })
    }
}

public struct MathMatrix: Codable, Equatable, Sendable {
    public var rows: [[Double]]
    public init(rows: [[Double]]) { self.rows = rows }

    public var rowCount: Int { rows.count }
    public var columnCount: Int { rows.first?.count ?? 0 }
    public var determinant: Double? {
        guard rowCount == columnCount else { return nil }
        var matrix = rows
        var sign = 1.0
        for column in 0..<columnCount {
            var pivot = column
            while pivot < rowCount, abs(matrix[pivot][column]) < 1e-12 { pivot += 1 }
            guard pivot < rowCount else { return 0 }
            if pivot != column {
                matrix.swapAt(pivot, column)
                sign *= -1
            }
            let pivotValue = matrix[column][column]
            for row in (column + 1)..<rowCount {
                let factor = matrix[row][column] / pivotValue
                for index in column..<columnCount {
                    matrix[row][index] -= factor * matrix[column][index]
                }
            }
            sign *= pivotValue
        }
        return sign
    }

    public var inverse: MathMatrix? {
        guard rowCount == columnCount else { return nil }
        let n = rowCount
        var augmented = rows.enumerated().map { index, row in
            row + (0..<n).map { $0 == index ? 1.0 : 0.0 }
        }
        for column in 0..<n {
            var pivot = column
            while pivot < n, abs(augmented[pivot][column]) < 1e-12 { pivot += 1 }
            guard pivot < n else { return nil }
            if pivot != column { augmented.swapAt(pivot, column) }
            let pivotValue = augmented[column][column]
            for index in 0..<(2 * n) { augmented[column][index] /= pivotValue }
            for row in 0..<n where row != column {
                let factor = augmented[row][column]
                for index in 0..<(2 * n) {
                    augmented[row][index] -= factor * augmented[column][index]
                }
            }
        }
        return MathMatrix(rows: augmented.map { Array($0[n..<(2 * n)]) })
    }

    public static func * (lhs: MathMatrix, rhs: MathMatrix) -> MathMatrix? {
        guard lhs.columnCount == rhs.rowCount else { return nil }
        var output = Array(
            repeating: Array(repeating: 0.0, count: rhs.columnCount),
            count: lhs.rowCount
        )
        for row in 0..<lhs.rowCount {
            for column in 0..<rhs.columnCount {
                for index in 0..<lhs.columnCount {
                    output[row][column] += lhs.rows[row][index] * rhs.rows[index][column]
                }
            }
        }
        return MathMatrix(rows: output)
    }

    public static func identity(_ size: Int) -> MathMatrix {
        MathMatrix(rows: (0..<size).map { row in
            (0..<size).map { $0 == row ? 1 : 0 }
        })
    }
}

private enum GaussianElimination {
    static func solve(matrix: [[Double]], rhs: [Double], names: [String]) -> [String: Double]? {
        guard matrix.count == rhs.count, matrix.allSatisfy({ $0.count == matrix.count }) else { return nil }
        let n = matrix.count
        var augmented = matrix.enumerated().map { $0.element + [rhs[$0.offset]] }
        for column in 0..<n {
            var pivot = column
            while pivot < n, abs(augmented[pivot][column]) < 1e-12 { pivot += 1 }
            guard pivot < n else { return nil }
            if pivot != column { augmented.swapAt(pivot, column) }
            let pivotValue = augmented[column][column]
            for index in column..<(n + 1) { augmented[column][index] /= pivotValue }
            for row in 0..<n where row != column {
                let factor = augmented[row][column]
                for index in column..<(n + 1) {
                    augmented[row][index] -= factor * augmented[column][index]
                }
            }
        }
        var result = [String: Double]()
        for index in 0..<n { result[names[index]] = augmented[index][n] }
        return result
    }
}

// MARK: - Geometry

public enum GeometrySolver {
    public static func point(_ id: UUID, in construction: GeometryConstruction) -> Vec2? {
        construction.points.first(where: { $0.id == id }).map { Vec2($0.x, $0.y) }
    }

    public static func lineIntersection(
        _ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2
    ) -> Vec2? {
        let denominator = (a.x - b.x) * (c.y - d.y) - (a.y - b.y) * (c.x - d.x)
        guard abs(denominator) > 1e-12 else { return nil }
        let determinantAB = a.x * b.y - a.y * b.x
        let determinantCD = c.x * d.y - c.y * d.x
        let x = (determinantAB * (c.x - d.x) - (a.x - b.x) * determinantCD) / denominator
        let y = (determinantAB * (c.y - d.y) - (a.y - b.y) * determinantCD) / denominator
        return Vec2(x, y)
    }

    public static func lineCircleIntersections(
        lineStart: Vec2, lineEnd: Vec2, center: Vec2, radius: Double
    ) -> [Vec2] {
        let dx = lineEnd.x - lineStart.x
        let dy = lineEnd.y - lineStart.y
        let fx = lineStart.x - center.x
        let fy = lineStart.y - center.y
        let a = dx * dx + dy * dy
        guard a > 1e-12 else { return [] }
        let b = 2 * (fx * dx + fy * dy)
        let c = fx * fx + fy * fy - radius * radius
        let discriminant = b * b - 4 * a * c
        guard discriminant >= 0 else { return [] }
        let root = sqrt(discriminant)
        return [(-b - root) / (2 * a), (-b + root) / (2 * a)].map {
            Vec2(lineStart.x + $0 * dx, lineStart.y + $0 * dy)
        }
    }

    public static func circleIntersections(
        centerA: Vec2, radiusA: Double, centerB: Vec2, radiusB: Double
    ) -> [Vec2] {
        let dx = centerB.x - centerA.x
        let dy = centerB.y - centerA.y
        let distance = hypot(dx, dy)
        guard distance > 1e-12,
              distance <= radiusA + radiusB + 1e-9,
              distance >= abs(radiusA - radiusB) - 1e-9 else { return [] }
        let a = (radiusA * radiusA - radiusB * radiusB + distance * distance) / (2 * distance)
        let hSquared = radiusA * radiusA - a * a
        guard hSquared >= -1e-9 else { return [] }
        let h = sqrt(max(0, hSquared))
        let mid = Vec2(centerA.x + a * dx / distance, centerA.y + a * dy / distance)
        if h < 1e-9 { return [mid] }
        return [
            Vec2(mid.x + h * dy / distance, mid.y - h * dx / distance),
            Vec2(mid.x - h * dy / distance, mid.y + h * dx / distance),
        ]
    }

    public static func intersections(in construction: GeometryConstruction) -> [Vec2] {
        var output: [Vec2] = []
        let points = Dictionary(uniqueKeysWithValues: construction.points.map { ($0.id, Vec2($0.x, $0.y)) })
        for segment in construction.segments {
            guard let start = points[segment.startID], let end = points[segment.endID] else { continue }
            for circle in construction.circles {
                guard let center = points[circle.centerID], let through = points[circle.throughID] else { continue }
                output.append(contentsOf: lineCircleIntersections(
                    lineStart: start,
                    lineEnd: end,
                    center: center,
                    radius: center.distance(to: through)
                ))
            }
        }
        for firstIndex in construction.segments.indices {
            for secondIndex in construction.segments.indices where secondIndex > firstIndex {
                let first = construction.segments[firstIndex]
                let second = construction.segments[secondIndex]
                guard let a = points[first.startID], let b = points[first.endID],
                      let c = points[second.startID], let d = points[second.endID] else { continue }
                if let intersection = lineIntersection(a, b, c, d) {
                    output.append(intersection)
                }
            }
        }
        for firstIndex in construction.circles.indices {
            for secondIndex in construction.circles.indices where secondIndex > firstIndex {
                let first = construction.circles[firstIndex]
                let second = construction.circles[secondIndex]
                guard let centerA = points[first.centerID], let throughA = points[first.throughID],
                      let centerB = points[second.centerID], let throughB = points[second.throughID] else { continue }
                output.append(contentsOf: circleIntersections(
                    centerA: centerA,
                    radiusA: centerA.distance(to: throughA),
                    centerB: centerB,
                    radiusB: centerB.distance(to: throughB)
                ))
            }
        }
        return output
    }
}
