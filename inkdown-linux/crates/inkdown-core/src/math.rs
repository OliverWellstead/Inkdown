//! A small, fast expression engine used by charts, graphs and inline maths.
//!
//! Supports arithmetic, implicit multiplication, the usual functions,
//! constants, parameters and factorial. Parsing produces an evaluable tree so
//! graphs can evaluate thousands of samples per frame without re-parsing.

use std::collections::BTreeMap;

#[derive(Clone, Debug, PartialEq)]
pub enum Expr {
    Number(f64),
    Variable(String),
    Unary(Box<Expr>),
    Binary(BinOp, Box<Expr>, Box<Expr>),
    Call(String, Vec<Expr>),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BinOp {
    Add,
    Sub,
    Mul,
    Div,
    Rem,
    Pow,
}

#[derive(Clone, Debug, PartialEq)]
enum Token {
    Number(f64),
    Ident(String),
    Plus,
    Minus,
    Star,
    Slash,
    Percent,
    Caret,
    Bang,
    LParen,
    RParen,
    Comma,
}

#[derive(Clone, Debug)]
pub struct CompiledExpr {
    pub source: String,
    expr: Expr,
}

#[derive(Clone, Debug, PartialEq)]
pub struct ParseError {
    pub message: String,
}

impl std::fmt::Display for ParseError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for ParseError {}

fn error<T>(message: impl Into<String>) -> Result<T, ParseError> {
    Err(ParseError { message: message.into() })
}

impl CompiledExpr {
    pub fn parse(source: &str) -> Result<Self, ParseError> {
        let normalized = normalize(source);
        if normalized.trim().is_empty() {
            return error("empty expression");
        }
        let tokens = tokenize(&normalized)?;
        let mut parser = Parser { tokens, position: 0 };
        let expr = parser.expression(0)?;
        if parser.position < parser.tokens.len() {
            return error("unexpected trailing input");
        }
        Ok(Self { source: source.to_string(), expr })
    }

    pub fn eval(&self, variables: &BTreeMap<String, f64>) -> f64 {
        eval_expr(&self.expr, variables)
    }

    pub fn eval_xy(&self, x: f64, y: f64, parameters: &BTreeMap<String, f64>) -> f64 {
        let mut context = parameters.clone();
        context.insert("x".into(), x);
        context.insert("y".into(), y);
        self.eval(&context)
    }
}

/// Parses an equation `left = right` into two evaluable sides.
pub fn split_equation(source: &str) -> Option<(&str, &str)> {
    let mut depth = 0i32;
    for (index, character) in source.char_indices() {
        match character {
            '(' | '[' => depth += 1,
            ')' | ']' => depth -= 1,
            '=' if depth == 0 => {
                let left = &source[..index];
                let right = &source[index + 1..];
                if CompiledExpr::parse(left).is_ok() && CompiledExpr::parse(right).is_ok() {
                    return Some((left, right));
                }
                return None;
            }
            _ => {}
        }
    }
    None
}

fn normalize(source: &str) -> String {
    let mut output = String::with_capacity(source.len());
    let chars: Vec<char> = source.chars().collect();
    let mut index = 0;
    while index < chars.len() {
        let character = chars[index];
        match character {
            'π' => output.push_str("pi"),
            'τ' => output.push_str("tau"),
            'φ' => output.push_str("phi"),
            '×' | '·' | '⋅' => output.push('*'),
            '÷' => output.push('/'),
            '−' | '–' => output.push('-'),
            '√' => output.push_str("sqrt"),
            '²' => output.push_str("^2"),
            '³' => output.push_str("^3"),
            '⁴' => output.push_str("^4"),
            '∞' => output.push_str("inf"),
            ',' if index + 1 < chars.len() && chars[index + 1].is_ascii_digit() => {
                // Thousands separator: 1,000 -> 1000, but leave argument commas.
                let previous_is_digit = output.chars().last().is_some_and(|c| c.is_ascii_digit());
                let rest_is_digits = chars[index + 1..]
                    .iter()
                    .take_while(|c| c.is_ascii_digit())
                    .count()
                    == 3
                    && chars
                        .get(index + 4)
                        .map(|c| !c.is_ascii_digit())
                        .unwrap_or(true);
                if previous_is_digit && rest_is_digits {
                    index += 1;
                    continue;
                }
                output.push(',');
            }
            character if character.is_whitespace() => {
                // Whitespace between two operands means multiplication: "x y".
                let previous = output.chars().last();
                let next = chars[index + 1..].iter().find(|c| !c.is_whitespace());
                if let (Some(previous), Some(next)) = (previous, next) {
                    if previous.is_alphanumeric() && next.is_alphanumeric() {
                        output.push('*');
                    }
                }
            }
            other => output.push(other),
        }
        index += 1;
    }
    output
}

fn tokenize(source: &str) -> Result<Vec<Token>, ParseError> {
    let chars: Vec<char> = source.chars().collect();
    let mut tokens = Vec::new();
    let mut index = 0;
    while index < chars.len() {
        let character = chars[index];
        if character.is_ascii_digit() || character == '.' {
            let start = index;
            let mut seen_dot = false;
            while index < chars.len() {
                let c = chars[index];
                if c.is_ascii_digit() {
                    index += 1;
                } else if c == '.' && !seen_dot {
                    seen_dot = true;
                    index += 1;
                } else if matches!(c, 'e' | 'E')
                    && index + 1 < chars.len()
                    && (chars[index + 1].is_ascii_digit()
                        || (matches!(chars[index + 1], '+' | '-')
                            && index + 2 < chars.len()
                            && chars[index + 2].is_ascii_digit()))
                {
                    index += 2;
                    while index < chars.len() && chars[index].is_ascii_digit() {
                        index += 1;
                    }
                } else {
                    break;
                }
            }
            let text: String = chars[start..index].iter().collect();
            let value = text.parse::<f64>().map_err(|_| ParseError {
                message: format!("invalid number {text}"),
            })?;
            tokens.push(Token::Number(value));
            continue;
        }
        if character.is_alphabetic() || character == '_' {
            let start = index;
            while index < chars.len() && (chars[index].is_alphanumeric() || chars[index] == '_') {
                index += 1;
            }
            tokens.push(Token::Ident(chars[start..index].iter().collect()));
            continue;
        }
        let token = match character {
            '+' => Token::Plus,
            '-' => Token::Minus,
            '*' => Token::Star,
            '/' => Token::Slash,
            '%' => Token::Percent,
            '^' => Token::Caret,
            '!' => Token::Bang,
            '(' | '[' | '{' => Token::LParen,
            ')' | ']' | '}' => Token::RParen,
            ',' => Token::Comma,
            other => return error(format!("unexpected character {other}")),
        };
        tokens.push(token);
        index += 1;
    }
    Ok(tokens)
}

struct Parser {
    tokens: Vec<Token>,
    position: usize,
}

impl Parser {
    fn peek(&self) -> Option<&Token> {
        self.tokens.get(self.position)
    }

    fn next(&mut self) -> Option<Token> {
        let token = self.tokens.get(self.position).cloned();
        if token.is_some() {
            self.position += 1;
        }
        token
    }

    fn expression(&mut self, min_precedence: u8) -> Result<Expr, ParseError> {
        let mut left = self.unary()?;
        loop {
            let Some(token) = self.peek() else { break };
            let (precedence, operator) = match token {
                Token::Plus => (1, BinOp::Add),
                Token::Minus => (1, BinOp::Sub),
                Token::Star => (2, BinOp::Mul),
                Token::Slash => (2, BinOp::Div),
                Token::Percent => (2, BinOp::Rem),
                Token::Caret => (4, BinOp::Pow),
                // Implicit multiplication binds like multiplication.
                Token::Number(_) | Token::Ident(_) | Token::LParen => (2, BinOp::Mul),
                _ => break,
            };
            if precedence < min_precedence {
                break;
            }
            if matches!(token, Token::Caret) {
                self.next();
                let right = self.expression(4)?;
                left = Expr::Binary(BinOp::Pow, Box::new(left), Box::new(right));
            } else if matches!(token, Token::Number(_) | Token::Ident(_) | Token::LParen) {
                // Do not consume; parse the right-hand factor directly.
                let right = self.unary()?;
                left = Expr::Binary(BinOp::Mul, Box::new(left), Box::new(right));
            } else {
                self.next();
                let right = self.expression(precedence + 1)?;
                left = Expr::Binary(operator, Box::new(left), Box::new(right));
            }
        }
        Ok(left)
    }

    fn unary(&mut self) -> Result<Expr, ParseError> {
        match self.peek() {
            Some(Token::Minus) => {
                self.next();
                // Power binds more tightly than a leading minus: -2^2 = -4.
                Ok(Expr::Unary(Box::new(self.expression(4)?)))
            }
            Some(Token::Plus) => {
                self.next();
                self.expression(4)
            }
            _ => self.power(),
        }
    }

    fn power(&mut self) -> Result<Expr, ParseError> {
        let mut value = self.atom()?;
        while matches!(self.peek(), Some(Token::Bang)) {
            self.next();
            value = Expr::Call("factorial".into(), vec![value]);
        }
        Ok(value)
    }

    fn atom(&mut self) -> Result<Expr, ParseError> {
        match self.next() {
            Some(Token::Number(value)) => Ok(Expr::Number(value)),
            Some(Token::Ident(name)) => {
                if is_function(&name) && matches!(self.peek(), Some(Token::LParen)) {
                    self.next();
                    let mut arguments = Vec::new();
                    if !matches!(self.peek(), Some(Token::RParen)) {
                        loop {
                            arguments.push(self.expression(0)?);
                            if matches!(self.peek(), Some(Token::Comma)) {
                                self.next();
                                if matches!(self.peek(), Some(Token::RParen)) {
                                    break;
                                }
                                continue;
                            }
                            break;
                        }
                    }
                    match self.next() {
                        Some(Token::RParen) => {}
                        _ => return error("missing closing parenthesis"),
                    }
                    Ok(Expr::Call(name.to_lowercase(), arguments))
                } else {
                    Ok(Expr::Variable(name))
                }
            }
            Some(Token::LParen) => {
                let inner = self.expression(0)?;
                match self.next() {
                    Some(Token::RParen) => Ok(inner),
                    _ => error("missing closing parenthesis"),
                }
            }
            _ => error("expected a number, variable or parenthesis"),
        }
    }
}

fn is_function(name: &str) -> bool {
    matches!(
        name.to_lowercase().as_str(),
        "sin" | "cos" | "tan" | "asin" | "acos" | "atan" | "atan2" | "arcsin"
            | "arccos" | "arctan" | "sinh" | "cosh" | "tanh" | "ln" | "log" | "log10"
            | "log2" | "sqrt" | "cbrt" | "abs" | "exp" | "floor" | "ceil" | "round"
            | "trunc" | "sign" | "sgn" | "min" | "max" | "pow" | "mod" | "hypot"
    )
}

fn eval_expr(expr: &Expr, variables: &BTreeMap<String, f64>) -> f64 {
    match expr {
        Expr::Number(value) => *value,
        Expr::Variable(name) => match name.as_str() {
            "pi" | "π" => std::f64::consts::PI,
            "tau" | "τ" => std::f64::consts::TAU,
            "phi" | "φ" => (1.0 + 5.0_f64.sqrt()) / 2.0,
            "e" => std::f64::consts::E,
            "inf" => f64::INFINITY,
            other => variables.get(other).copied().unwrap_or(f64::NAN),
        },
        Expr::Unary(value) => -eval_expr(value, variables),
        Expr::Binary(operator, left, right) => {
            let a = eval_expr(left, variables);
            let b = eval_expr(right, variables);
            match operator {
                BinOp::Add => a + b,
                BinOp::Sub => a - b,
                BinOp::Mul => a * b,
                BinOp::Div => a / b,
                BinOp::Rem => a % b,
                BinOp::Pow => a.powf(b),
            }
        }
        Expr::Call(name, arguments) => {
            let values: Vec<f64> = arguments.iter().map(|a| eval_expr(a, variables)).collect();
            call(name, &values)
        }
    }
}

fn call(name: &str, values: &[f64]) -> f64 {
    let first = values.first().copied().unwrap_or(f64::NAN);
    let second = values.get(1).copied().unwrap_or(f64::NAN);
    match name {
        "sin" => first.sin(),
        "cos" => first.cos(),
        "tan" => first.tan(),
        "asin" | "arcsin" => first.asin(),
        "acos" | "arccos" => first.acos(),
        "atan" | "arctan" => first.atan(),
        "atan2" => first.atan2(second),
        "sinh" => first.sinh(),
        "cosh" => first.cosh(),
        "tanh" => first.tanh(),
        "ln" => first.ln(),
        "log" => {
            // Matches the macOS and web editions: `log(x)` is base 10 and
            // `log(base, x)` is a logarithm in that base.
            if values.len() > 1 {
                second.ln() / first.ln()
            } else {
                first.log10()
            }
        }
        "log10" => first.log10(),
        "log2" => first.log2(),
        "sqrt" => first.sqrt(),
        "cbrt" => first.cbrt(),
        "abs" => first.abs(),
        "exp" => first.exp(),
        "floor" => first.floor(),
        "ceil" => first.ceil(),
        "round" => first.round(),
        "trunc" => first.trunc(),
        "sign" | "sgn" => first.signum(),
        "min" => values.iter().copied().fold(f64::INFINITY, f64::min),
        "max" => values.iter().copied().fold(f64::NEG_INFINITY, f64::max),
        "pow" => first.powf(second),
        "mod" => first % second,
        "hypot" => first.hypot(second),
        "factorial" => {
            if first < 0.0 || first.fract() != 0.0 || first > 170.0 {
                f64::NAN
            } else {
                (1..=first as u64).map(|n| n as f64).product()
            }
        }
        _ => f64::NAN,
    }
}

/// A compact unicode rendering of an expression, used where typesetting is not
/// available (titles, captions and search previews).
pub fn unicode_math(source: &str) -> String {
    let mut text = source.trim().to_string();
    for (from, to) in [
        ("\\alpha", "α"), ("\\beta", "β"), ("\\gamma", "γ"), ("\\delta", "δ"),
        ("\\epsilon", "ε"), ("\\theta", "θ"), ("\\lambda", "λ"), ("\\mu", "μ"),
        ("\\pi", "π"), ("\\sigma", "σ"), ("\\tau", "τ"), ("\\phi", "φ"),
        ("\\omega", "ω"), ("\\times", "×"), ("\\cdot", "·"), ("\\div", "÷"),
        ("\\pm", "±"), ("\\infty", "∞"), ("\\le", "≤"), ("\\ge", "≥"),
        ("\\ne", "≠"), ("\\approx", "≈"), ("\\to", "→"),
    ] {
        text = text.replace(from, to);
    }
    text = text.replace("\\sqrt", "√").replace("\\sum", "∑").replace("\\int", "∫");
    while let Some(start) = text.find("\\frac{") {
        let rest = &text[start..];
        let Some(close) = matching_brace(rest, 5) else { break };
        let numerator = &rest[6..close];
        let after = &rest[close + 1..];
        let Some(end) = matching_brace(after, 0) else { break };
        let denominator = &after[1..end];
        let replacement = format!("({numerator})/({denominator})");
        text = format!("{}{}{}", &text[..start], replacement, &after[end + 1..]);
    }
    for (from, to) in [
        ("\\,", " "), ("\\;", " "), ("\\!", ""), ("\\quad", "  "),
        ("\\left", ""), ("\\right", ""),
    ] {
        text = text.replace(from, to);
    }
    text = text.replace('{', "").replace('}', "");
    for (from, to) in [
        ("^0", "⁰"), ("^1", "¹"), ("^2", "²"), ("^3", "³"), ("^4", "⁴"),
        ("^5", "⁵"), ("^6", "⁶"), ("^7", "⁷"), ("^8", "⁸"), ("^9", "⁹"),
        ("^-", "⁻"), ("^+", "⁺"), ("^n", "ⁿ"), ("^i", "ⁱ"),
        ("_0", "₀"), ("_1", "₁"), ("_2", "₂"), ("_3", "₃"), ("_4", "₄"),
        ("_5", "₅"), ("_6", "₆"), ("_7", "₇"), ("_8", "₈"), ("_9", "₉"),
        ("_-", "₋"), ("_+", "₊"),
    ] {
        text = text.replace(from, to);
    }
    text
}

fn matching_brace(source: &str, open_index: usize) -> Option<usize> {
    let mut depth = 0;
    for (index, character) in source.char_indices().skip(open_index) {
        if character == '{' {
            depth += 1;
        } else if character == '}' {
            depth -= 1;
            if depth == 0 {
                return Some(index);
            }
        }
    }
    None
}

/// Formats a number for axis labels, trimming trailing zeros.
pub fn format_number(value: f64) -> String {
    if !value.is_finite() {
        return "—".into();
    }
    if value == 0.0 {
        return "0".into();
    }
    let magnitude = value.abs();
    if !(1e-4..1e7).contains(&magnitude) {
        return format!("{value:.1e}");
    }
    let rounded = (value * 1e6).round() / 1e6;
    let mut text = format!("{rounded:.6}");
    if text.contains('.') {
        while text.ends_with('0') {
            text.pop();
        }
        if text.ends_with('.') {
            text.pop();
        }
    }
    text
}

#[cfg(test)]
mod tests {
    use super::*;

    fn eval(source: &str) -> f64 {
        CompiledExpr::parse(source).unwrap().eval(&BTreeMap::new())
    }

    fn eval_with(source: &str, variables: &[(&str, f64)]) -> f64 {
        let context = variables.iter().map(|(k, v)| (k.to_string(), *v)).collect();
        CompiledExpr::parse(source).unwrap().eval(&context)
    }

    #[test]
    fn arithmetic_precedence() {
        assert_eq!(eval("2 + 3 * 4"), 14.0);
        assert_eq!(eval("(2 + 3) * 4"), 20.0);
        assert_eq!(eval("2^3^2"), 512.0);
        assert_eq!(eval("-2^2"), -4.0);
        assert_eq!(eval("10 % 4"), 2.0);
    }

    #[test]
    fn implicit_multiplication_and_parameters() {
        assert_eq!(eval_with("2x", &[("x", 3.0)]), 6.0);
        assert_eq!(eval_with("a(x + 1)", &[("a", 2.0), ("x", 4.0)]), 10.0);
        assert_eq!(eval_with("x y", &[("x", 2.0), ("y", 5.0)]), 10.0);
        assert!((eval("sin(pi / 2)") - 1.0).abs() < 1e-12);
    }

    #[test]
    fn functions() {
        assert_eq!(eval("sqrt(16)"), 4.0);
        assert_eq!(eval("abs(-3)"), 3.0);
        assert_eq!(eval("max(2, 7, 4)"), 7.0);
        assert_eq!(eval("log(2, 8)"), 3.0);
        assert_eq!(eval("log(100)"), 2.0);
        assert_eq!(eval("5!"), 120.0);
    }

    #[test]
    fn unicode_math_nested_fraction() {
        let rendered = unicode_math("\\int_{0}^{\\infty} e^{-x^2}\\,dx = \\frac{\\sqrt{\\pi}}{2}");
        println!("rendered: {rendered}");
        assert!(rendered.contains("(√π)/(2)"), "{rendered}");
    }

    #[test]
    fn unicode_input() {
        assert!((eval("2 × 3") - 6.0).abs() < 1e-12);
        assert!((eval("π") - std::f64::consts::PI).abs() < 1e-12);
    }

    #[test]
    fn errors_are_reported() {
        assert!(CompiledExpr::parse("").is_err());
        assert!(CompiledExpr::parse("x +").is_err());
        assert!(CompiledExpr::parse("(x").is_err());
        assert!(CompiledExpr::parse("x @ y").is_err());
    }

    #[test]
    fn equations_split() {
        assert_eq!(split_equation("x^2 + y^2 = 25"), Some(("x^2 + y^2 ", " 25")));
        assert_eq!(split_equation("x + = 2"), None);
        assert_eq!(split_equation("x"), None);
    }
}
