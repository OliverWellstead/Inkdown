// Ported from InkdownCore/MathExpression.swift. A small numerical expression
// language for function graphs, chart rows, and parameter sliders.

export class MathExpressionError extends Error {
  position: number;

  constructor(message: string, position = 0) {
    super(position > 0 ? `${message} (character ${position + 1})` : message);
    this.name = "MathExpressionError";
    this.position = position;
  }
}

type Token =
  | { kind: "number"; value: number; position: number }
  | { kind: "name"; value: string; position: number }
  | { kind: "symbol"; value: string; position: number }
  | { kind: "leftParen"; position: number }
  | { kind: "rightParen"; position: number }
  | { kind: "comma"; position: number }
  | { kind: "question"; position: number }
  | { kind: "colon"; position: number }
  | { kind: "end"; position: number };

type Node =
  | { kind: "number"; value: number }
  | { kind: "variable"; name: string }
  | { kind: "unary"; op: string; child: Node }
  | { kind: "binary"; op: string; left: Node; right: Node }
  | { kind: "call"; name: string; args: Node[] }
  | { kind: "ternary"; condition: Node; then: Node; otherwise: Node };

const CONSTANTS: Record<string, number> = {
  pi: Math.PI,
  "π": Math.PI,
  e: Math.E,
  tau: Math.PI * 2,
  "τ": Math.PI * 2,
  phi: (1 + Math.sqrt(5)) / 2,
  "φ": (1 + Math.sqrt(5)) / 2,
};

const ARITY: Record<string, [number, number]> = {
  sin: [1, 1], cos: [1, 1], tan: [1, 1],
  asin: [1, 1], acos: [1, 1], atan: [1, 1], atan2: [2, 2],
  sinh: [1, 1], cosh: [1, 1], tanh: [1, 1],
  asinh: [1, 1], acosh: [1, 1], atanh: [1, 1],
  sec: [1, 1], csc: [1, 1], cot: [1, 1],
  ln: [1, 1], log: [1, 2], exp: [1, 1],
  sqrt: [1, 1], cbrt: [1, 1], root: [2, 2],
  abs: [1, 1], sign: [1, 1],
  floor: [1, 1], ceil: [1, 1], round: [1, 1], trunc: [1, 1],
  mod: [2, 2], pow: [2, 2], hypot: [2, 2], clamp: [3, 3],
  min: [1, 16], max: [1, 16],
  factorial: [1, 1], ncr: [2, 2], npr: [2, 2],
  if: [3, 3],
};

function factorial(value: number): number {
  if (!Number.isInteger(value) || value < 0 || value > 170) return NaN;
  let result = 1;
  for (let index = 2; index <= value; index += 1) result *= index;
  return result;
}

function apply(name: string, args: number[]): number {
  switch (name) {
    case "sin": return Math.sin(args[0]);
    case "cos": return Math.cos(args[0]);
    case "tan": return Math.tan(args[0]);
    case "asin": return Math.asin(args[0]);
    case "acos": return Math.acos(args[0]);
    case "atan": return Math.atan(args[0]);
    case "atan2": return Math.atan2(args[0], args[1]);
    case "sinh": return Math.sinh(args[0]);
    case "cosh": return Math.cosh(args[0]);
    case "tanh": return Math.tanh(args[0]);
    case "asinh": return Math.asinh(args[0]);
    case "acosh": return Math.acosh(args[0]);
    case "atanh": return Math.atanh(args[0]);
    case "sec": return 1 / Math.cos(args[0]);
    case "csc": return 1 / Math.sin(args[0]);
    case "cot": return Math.cos(args[0]) / Math.sin(args[0]);
    case "ln": return Math.log(args[0]);
    case "log": return args.length === 2 ? Math.log(args[1]) / Math.log(args[0]) : Math.log10(args[0]);
    case "exp": return Math.exp(args[0]);
    case "sqrt": return Math.sqrt(args[0]);
    case "cbrt": return Math.cbrt(args[0]);
    case "root": {
      if (args[0] === 0) return NaN;
      const degree = args[0];
      const radicand = args[1];
      if (radicand < 0) {
        if (Number.isInteger(degree) && Math.abs(degree % 2) === 1) {
          return -Math.pow(-radicand, 1 / degree);
        }
        return NaN;
      }
      return Math.pow(radicand, 1 / degree);
    }
    case "abs": return Math.abs(args[0]);
    case "sign": return args[0] === 0 ? 0 : args[0] > 0 ? 1 : -1;
    case "floor": return Math.floor(args[0]);
    case "ceil": return Math.ceil(args[0]);
    case "round": return Math.round(args[0]);
    case "trunc": return Math.trunc(args[0]);
    case "mod": return args[0] % args[1];
    case "pow": return Math.pow(args[0], args[1]);
    case "hypot": return Math.hypot(args[0], args[1]);
    case "clamp": return Math.min(Math.max(args[0], args[1]), args[2]);
    case "min": return Math.min(...args);
    case "max": return Math.max(...args);
    case "factorial": return factorial(args[0]);
    case "ncr": return factorial(args[0]) / (factorial(args[1]) * factorial(args[0] - args[1]));
    case "npr": return factorial(args[0]) / factorial(args[0] - args[1]);
    default: return NaN;
  }
}

class Lexer {
  private characters: string[];
  private index = 0;

  constructor(source: string) {
    this.characters = [...source];
  }

  tokenize(): Token[] {
    const tokens: Token[] = [];
    while (this.index < this.characters.length) {
      const character = this.characters[this.index];
      if (/\s/.test(character)) {
        this.index += 1;
        continue;
      }
      if (/[0-9]/.test(character) || (character === "." && /[0-9]/.test(this.peek(1) ?? ""))) {
        tokens.push(this.lexNumber());
        continue;
      }
      if (/[A-Za-z]/.test(character)) {
        tokens.push(this.lexName());
        continue;
      }
      tokens.push(this.lexSymbol());
    }
    tokens.push({ kind: "end", position: this.characters.length });
    return tokens;
  }

  private peek(offset: number): string | undefined {
    return this.characters[this.index + offset];
  }

  private lexNumber(): Token {
    const start = this.index;
    let text = "";
    let seenDot = false;
    while (this.index < this.characters.length) {
      const character = this.characters[this.index];
      if (/[0-9]/.test(character)) {
        text += character;
        this.index += 1;
      } else if (character === "." && !seenDot) {
        seenDot = true;
        text += character;
        this.index += 1;
      } else {
        break;
      }
    }
    if (this.peek(0) === "e" || this.peek(0) === "E") {
      let lookahead = 1;
      if (this.peek(lookahead) === "+" || this.peek(lookahead) === "-") lookahead += 1;
      if (/[0-9]/.test(this.peek(lookahead) ?? "")) {
        text += "e";
        this.index += 1;
        if (this.peek(0) === "+" || this.peek(0) === "-") {
          text += this.characters[this.index];
          this.index += 1;
        }
        while (/[0-9]/.test(this.peek(0) ?? "")) {
          text += this.characters[this.index];
          this.index += 1;
        }
      }
    }
    const value = Number(text);
    if (!Number.isFinite(value)) {
      throw new MathExpressionError(`Malformed number “${text}”`, start);
    }
    return { kind: "number", value, position: start };
  }

  private lexName(): Token {
    const start = this.index;
    let name = "";
    while (/[A-Za-z]/.test(this.peek(0) ?? "")) {
      name += this.characters[this.index];
      this.index += 1;
    }
    return { kind: "name", value: name.toLowerCase(), position: start };
  }

  private lexSymbol(): Token {
    const start = this.index;
    const character = this.characters[this.index];
    const single = (kind: Token["kind"], value?: string): Token => {
      this.index += 1;
      if (kind === "symbol") return { kind, value: value ?? character, position: start };
      return { kind, position: start } as Token;
    };
    const pair = (second: string, value: string): Token | null => {
      if (this.peek(1) !== second) return null;
      this.index += 2;
      return { kind: "symbol", value, position: start };
    };

    switch (character) {
      case "+":
      case "-":
      case "*":
      case "/":
      case "^":
      case "%":
        if (character === "*") {
          const double = pair("*", "^");
          if (double) return double;
        }
        return single("symbol", character);
      case "!":
        return pair("=", "!=") ?? single("symbol", "!");
      case "<":
        return pair("=", "<=") ?? single("symbol", "<");
      case ">":
        return pair("=", ">=") ?? single("symbol", ">");
      case "=":
        if (pair("=", "==")) return { kind: "symbol", value: "==", position: start };
        throw new MathExpressionError("Use == to compare values", start);
      case "(":
        return single("leftParen");
      case ")":
        return single("rightParen");
      case "[":
        return single("leftParen");
      case "]":
        return single("rightParen");
      case ",":
        return single("comma");
      case "?":
        return single("question");
      case ":":
        return single("colon");
      default:
        throw new MathExpressionError(`Unexpected character “${character}”`, start);
    }
  }
}

class Parser {
  private tokens: Token[];
  private index = 0;

  constructor(tokens: Token[]) {
    this.tokens = tokens;
  }

  parse(): Node {
    const node = this.parseTernary();
    if (this.peek.kind !== "end") {
      throw new MathExpressionError(`Unexpected ${this.describe(this.peek)}`, this.peek.position);
    }
    return node;
  }

  private get peek(): Token {
    return this.tokens[Math.min(this.index, this.tokens.length - 1)];
  }

  private match(symbol: string): boolean {
    if (this.peek.kind === "symbol" && this.peek.value === symbol) {
      this.index += 1;
      return true;
    }
    return false;
  }

  private parseTernary(): Node {
    const condition = this.parseComparison();
    const question = this.peek;
    if (question.kind !== "question") return condition;
    this.index += 1;
    const then = this.parseTernary();
    const colon = this.peek;
    if (colon.kind !== "colon") {
      throw new MathExpressionError("Expected “:” in a conditional", colon.position);
    }
    this.index += 1;
    const otherwise = this.parseTernary();
    return { kind: "ternary", condition, then, otherwise };
  }

  private parseComparison(): Node {
    let node = this.parseAdditive();
    const comparisons = new Set(["<", "<=", ">", ">=", "==", "!="]);
    while (this.peek.kind === "symbol" && comparisons.has(this.peek.value)) {
      const op = this.peek.value;
      this.index += 1;
      node = { kind: "binary", op, left: node, right: this.parseAdditive() };
    }
    return node;
  }

  private parseAdditive(): Node {
    let node = this.parseMultiplicative();
    for (;;) {
      if (this.match("+")) node = { kind: "binary", op: "+", left: node, right: this.parseMultiplicative() };
      else if (this.match("-")) node = { kind: "binary", op: "-", left: node, right: this.parseMultiplicative() };
      else return node;
    }
  }

  private parseMultiplicative(): Node {
    let node = this.parseUnary();
    for (;;) {
      if (this.match("*")) node = { kind: "binary", op: "*", left: node, right: this.parseUnary() };
      else if (this.match("/")) node = { kind: "binary", op: "/", left: node, right: this.parseUnary() };
      else if (this.match("%")) node = { kind: "binary", op: "%", left: node, right: this.parseUnary() };
      else if (
        this.peek.kind === "number" ||
        this.peek.kind === "name" ||
        this.peek.kind === "leftParen"
      ) {
        node = { kind: "binary", op: "*", left: node, right: this.parseUnary() };
      } else {
        return node;
      }
    }
  }

  private parseUnary(): Node {
    if (this.match("+")) return { kind: "unary", op: "+", child: this.parseUnary() };
    if (this.match("-")) return { kind: "unary", op: "-", child: this.parseUnary() };
    return this.parsePower();
  }

  private parsePower(): Node {
    let node = this.parsePrimary();
    while (this.match("!")) {
      node = { kind: "call", name: "factorial", args: [node] };
    }
    if (this.match("^")) {
      node = { kind: "binary", op: "^", left: node, right: this.parseUnary() };
    }
    return node;
  }

  private parsePrimary(): Node {
    const token = this.peek;
    if (token.kind === "number") {
      this.index += 1;
      return { kind: "number", value: token.value };
    }
    if (token.kind === "name") {
      this.index += 1;
      if (this.peek.kind === "leftParen") return this.parseCall(token.value, token.position);
      if (ARITY[token.value]) {
        throw new MathExpressionError(`${token.value} needs parentheses, for example ${token.value}(x)`, token.position);
      }
      if (CONSTANTS[token.value] !== undefined) {
        return { kind: "number", value: CONSTANTS[token.value] };
      }
      return { kind: "variable", name: token.value };
    }
    if (token.kind === "leftParen") {
      this.index += 1;
      const node = this.parseTernary();
      if (this.peek.kind !== "rightParen") {
        throw new MathExpressionError("Expected “)”", this.peek.position);
      }
      this.index += 1;
      return node;
    }
    throw new MathExpressionError("Expected a number, variable, or “(”", token.position);
  }

  private parseCall(name: string, position: number): Node {
    this.index += 1;
    const args: Node[] = [];
    const first = this.peek;
    if (first.kind === "rightParen") {
      this.index += 1;
    } else {
      args.push(this.parseTernary());
      while (true) {
        const comma = this.peek;
        if (comma.kind !== "comma") break;
        this.index += 1;
        args.push(this.parseTernary());
      }
      const closing = this.peek;
      if (closing.kind !== "rightParen") {
        throw new MathExpressionError("Expected “)”", closing.position);
      }
      this.index += 1;
    }
    const arity = ARITY[name];
    if (!arity) throw new MathExpressionError(`Unknown function “${name}”`, position);
    if (args.length < arity[0] || args.length > arity[1]) {
      const expected = arity[0] === arity[1] ? `${arity[0]}` : `${arity[0]}–${arity[1]}`;
      throw new MathExpressionError(
        `${name} takes ${expected} argument${arity[1] === 1 ? "" : "s"}`,
        position,
      );
    }
    return { kind: "call", name, args };
  }

  private describe(token: Token): string {
    switch (token.kind) {
      case "number": return `number ${token.value}`;
      case "name": return `“${token.value}”`;
      case "symbol": return `“${token.value}”`;
      case "leftParen": return "“(”";
      case "rightParen": return "“)”";
      case "comma": return "“,”";
      case "question": return "“?”";
      case "colon": return "“:”";
      case "end": return "the end of the expression";
    }
  }
}

function evaluateNode(node: Node, x: number | undefined, values: Record<string, number>): number {
  switch (node.kind) {
    case "number":
      return node.value;
    case "variable":
      if (node.name === "x" && x !== undefined) return x;
      return values[node.name] ?? NaN;
    case "unary": {
      const value = evaluateNode(node.child, x, values);
      return node.op === "-" ? -value : value;
    }
    case "binary": {
      const a = evaluateNode(node.left, x, values);
      const b = evaluateNode(node.right, x, values);
      switch (node.op) {
        case "+": return a + b;
        case "-": return a - b;
        case "*": return a * b;
        case "/": return a / b;
        case "%": return a % b;
        case "^": return Math.pow(a, b);
        case "<": return a < b ? 1 : 0;
        case "<=": return a <= b ? 1 : 0;
        case ">": return a > b ? 1 : 0;
        case ">=": return a >= b ? 1 : 0;
        case "==": return a === b ? 1 : 0;
        case "!=": return a !== b ? 1 : 0;
        default: return NaN;
      }
    }
    case "call": {
      if (node.name === "if") {
        const condition = evaluateNode(node.args[0], x, values);
        if (!Number.isFinite(condition)) return NaN;
        return condition !== 0
          ? evaluateNode(node.args[1], x, values)
          : evaluateNode(node.args[2], x, values);
      }
      return apply(node.name, node.args.map((argument) => evaluateNode(argument, x, values)));
    }
    case "ternary": {
      const condition = evaluateNode(node.condition, x, values);
      if (!Number.isFinite(condition)) return NaN;
      return condition !== 0
        ? evaluateNode(node.then, x, values)
        : evaluateNode(node.otherwise, x, values);
    }
  }
}

export interface CompiledExpression {
  source: string;
  evaluate(x?: number, parameters?: Record<string, number>): number;
}

const cache = new Map<string, { expression?: CompiledExpression; error?: MathExpressionError }>();

export function compileExpression(source: string): CompiledExpression {
  const trimmed = source.trim();
  if (!trimmed) throw new MathExpressionError("Enter an expression", 0);
  const tokens = new Lexer(trimmed).tokenize();
  const root = new Parser(tokens).parse();
  return {
    source: trimmed,
    evaluate(x?: number, parameters: Record<string, number> = {}): number {
      return evaluateNode(root, x, parameters);
    },
  };
}

export function cachedExpression(source: string): { expression?: CompiledExpression; error?: MathExpressionError } {
  const existing = cache.get(source);
  if (existing) return existing;
  let result: { expression?: CompiledExpression; error?: MathExpressionError };
  try {
    result = { expression: compileExpression(source) };
  } catch (error) {
    result = {
      error: error instanceof MathExpressionError ? error : new MathExpressionError(String(error)),
    };
  }
  if (cache.size >= 512) {
    const oldest = cache.keys().next().value;
    if (oldest !== undefined) cache.delete(oldest);
  }
  cache.set(source, result);
  return result;
}

/** Evaluates an expression, returning NaN rather than throwing. */
export function evaluateExpression(
  source: string,
  x?: number,
  parameters: Record<string, number> = {},
): number {
  const compiled = cachedExpression(source);
  if (!compiled.expression) return NaN;
  return compiled.expression.evaluate(x, parameters);
}

export function expressionError(source: string): string | null {
  const compiled = cachedExpression(source);
  return compiled.error ? compiled.error.message : null;
}
