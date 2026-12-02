import Foundation

// MARK: - Snippet catalog

public enum MathSnippetCategory: String, CaseIterable, Identifiable, Sendable {
    case basics
    case calculus
    case vectors
    case complexNumbers
    case matrices
    case trigonometry
    case proof
    case statistics

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .basics: "Basics"
        case .calculus: "Calculus"
        case .vectors: "Vectors"
        case .complexNumbers: "Complex Numbers"
        case .matrices: "Matrices"
        case .trigonometry: "Trigonometry"
        case .proof: "Proof & Sets"
        case .statistics: "Statistics"
        }
    }
}

public struct MathSnippet: Identifiable, Equatable, Sendable {
    /// Marks where the caret should land, and where a selection is substituted.
    public static let placeholder = "$0"

    public let id: String
    public let title: String
    public let category: MathSnippetCategory
    /// LaTeX without surrounding math delimiters. `$0` marks the caret.
    public let latex: String
    public let keywords: [String]

    public init(
        id: String,
        title: String,
        category: MathSnippetCategory,
        latex: String,
        keywords: [String] = []
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.latex = latex
        self.keywords = keywords
    }
}

public enum MathSnippetCatalog {
    /// Ready-to-insert LaTeX for the topics a Specialist Mathematics student
    /// reaches for most often: calculus, vectors, complex numbers, matrices,
    /// trigonometry, proof, and statistics.
    public static let all: [MathSnippet] = [
        // MARK: Basics

        MathSnippet(
            id: "fraction",
            title: "Fraction",
            category: .basics,
            latex: "\\frac{\(MathSnippet.placeholder)}{}",
            keywords: ["frac", "divide", "quotient", "ratio"]
        ),
        MathSnippet(
            id: "square-root",
            title: "Square root",
            category: .basics,
            latex: "\\sqrt{\(MathSnippet.placeholder)}",
            keywords: ["sqrt", "radical", "root"]
        ),
        MathSnippet(
            id: "nth-root",
            title: "nth root",
            category: .basics,
            latex: "\\sqrt[n]{\(MathSnippet.placeholder)}",
            keywords: ["root", "radical", "index"]
        ),
        MathSnippet(
            id: "absolute-value",
            title: "Absolute value",
            category: .basics,
            latex: "\\left|\(MathSnippet.placeholder)\\right|",
            keywords: ["modulus", "absolute", "magnitude"]
        ),
        MathSnippet(
            id: "piecewise",
            title: "Piecewise function",
            category: .basics,
            latex: "f(x) = \\begin{cases} \(MathSnippet.placeholder) & x \\geq 0 \\\\ 0 & x < 0 \\end{cases}",
            keywords: ["cases", "piecewise", "branch", "conditional"]
        ),

        // MARK: Calculus

        MathSnippet(
            id: "definite-integral",
            title: "Definite integral",
            category: .calculus,
            latex: "\\int_{}^{} \(MathSnippet.placeholder) \\, dx",
            keywords: ["integral", "integrate", "area", "definite", "antiderivative"]
        ),
        MathSnippet(
            id: "indefinite-integral",
            title: "Indefinite integral",
            category: .calculus,
            latex: "\\int \(MathSnippet.placeholder) \\, dx",
            keywords: ["integral", "integrate", "antiderivative"]
        ),
        MathSnippet(
            id: "derivative",
            title: "Derivative",
            category: .calculus,
            latex: "\\frac{d}{dx}\\left( \(MathSnippet.placeholder) \\right)",
            keywords: ["derivative", "differentiate", "dy dx", "gradient"]
        ),
        MathSnippet(
            id: "limit",
            title: "Limit",
            category: .calculus,
            latex: "\\lim_{x \\to \(MathSnippet.placeholder)}",
            keywords: ["limit", "approaches", "tends"]
        ),
        MathSnippet(
            id: "summation",
            title: "Summation",
            category: .calculus,
            latex: "\\sum_{k=1}^{n} \(MathSnippet.placeholder)",
            keywords: ["sum", "sigma", "series", "summation"]
        ),
        MathSnippet(
            id: "first-principles",
            title: "Derivative from first principles",
            category: .calculus,
            latex: "f'(x) = \\lim_{h \\to 0} \\frac{f(x+h)-f(x)}{h}",
            keywords: ["first principles", "derivative", "limit", "differentiate"]
        ),
        MathSnippet(
            id: "chain-rule",
            title: "Chain rule",
            category: .calculus,
            latex: "\\frac{dy}{dx} = \\frac{dy}{du} \\cdot \\frac{du}{dx}",
            keywords: ["chain rule", "differentiate", "composite"]
        ),
        MathSnippet(
            id: "integration-by-parts",
            title: "Integration by parts",
            category: .calculus,
            latex: "\\int u \\, dv = uv - \\int v \\, du",
            keywords: ["integration by parts", "integral", "parts"]
        ),
        MathSnippet(
            id: "differential-equation",
            title: "Differential equation",
            category: .calculus,
            latex: "\\frac{dy}{dx} = \(MathSnippet.placeholder)",
            keywords: ["differential equation", "ode", "derivative", "solve"]
        ),

        // MARK: Vectors

        MathSnippet(
            id: "vector",
            title: "Vector",
            category: .vectors,
            latex: "\\vec{\(MathSnippet.placeholder)}",
            keywords: ["vector", "arrow", "direction"]
        ),
        MathSnippet(
            id: "unit-vector",
            title: "Unit vector",
            category: .vectors,
            latex: "\\hat{\(MathSnippet.placeholder)}",
            keywords: ["unit vector", "direction", "normalise", "normalize"]
        ),
        MathSnippet(
            id: "vector-magnitude",
            title: "Magnitude",
            category: .vectors,
            latex: "\\left|\\vec{\(MathSnippet.placeholder)}\\right|",
            keywords: ["magnitude", "length", "norm", "modulus", "vector"]
        ),
        MathSnippet(
            id: "dot-product",
            title: "Dot product",
            category: .vectors,
            latex: "\\vec{a} \\cdot \\vec{b} = \(MathSnippet.placeholder)",
            keywords: ["dot product", "scalar product", "vector", "angle"]
        ),
        MathSnippet(
            id: "cross-product",
            title: "Cross product",
            category: .vectors,
            latex: "\\vec{a} \\times \\vec{b} = \(MathSnippet.placeholder)",
            keywords: ["cross product", "vector product", "normal"]
        ),
        MathSnippet(
            id: "vector-projection",
            title: "Projection",
            category: .vectors,
            latex: "\\mathrm{proj}_{\\vec{b}}\\,\\vec{a} = \(MathSnippet.placeholder)",
            keywords: ["projection", "project", "component", "vector"]
        ),
        MathSnippet(
            id: "parametric-line",
            title: "Parametric line",
            category: .vectors,
            latex: "\\vec{r}(t) = \\vec{a} + t\\vec{d}",
            keywords: ["parametric", "line", "vector equation", "direction"]
        ),

        // MARK: Complex numbers

        MathSnippet(
            id: "complex-rectangular",
            title: "Rectangular form",
            category: .complexNumbers,
            latex: "z = a + bi",
            keywords: ["complex", "rectangular", "cartesian", "real imaginary"]
        ),
        MathSnippet(
            id: "complex-polar",
            title: "Polar form",
            category: .complexNumbers,
            latex: "z = r\\left(\\cos\\theta + i\\sin\\theta\\right)",
            keywords: ["complex", "polar", "modulus argument", "cis"]
        ),
        MathSnippet(
            id: "complex-exponential",
            title: "Exponential form",
            category: .complexNumbers,
            latex: "z = re^{i\\theta}",
            keywords: ["complex", "exponential", "euler", "polar"]
        ),
        MathSnippet(
            id: "complex-modulus",
            title: "Modulus",
            category: .complexNumbers,
            latex: "|z| = \\sqrt{a^2 + b^2}",
            keywords: ["complex", "modulus", "magnitude", "absolute"]
        ),
        MathSnippet(
            id: "complex-argument",
            title: "Argument",
            category: .complexNumbers,
            latex: "\\arg(z) = \(MathSnippet.placeholder)",
            keywords: ["complex", "argument", "angle", "arg"]
        ),
        MathSnippet(
            id: "complex-conjugate",
            title: "Conjugate",
            category: .complexNumbers,
            latex: "\\overline{z} = \(MathSnippet.placeholder)",
            keywords: ["complex", "conjugate", "bar"]
        ),
        MathSnippet(
            id: "de-moivre",
            title: "De Moivre’s theorem",
            category: .complexNumbers,
            latex: "\\left(\\cos\\theta + i\\sin\\theta\\right)^n = \\cos(n\\theta) + i\\sin(n\\theta)",
            keywords: ["de moivre", "complex", "power", "theorem"]
        ),
        MathSnippet(
            id: "complex-roots",
            title: "nth roots",
            category: .complexNumbers,
            latex: "z_k = r^{1/n}\\left(\\cos\\frac{\\theta + 2k\\pi}{n} + i\\sin\\frac{\\theta + 2k\\pi}{n}\\right)",
            keywords: ["complex", "roots", "nth root", "de moivre"]
        ),

        // MARK: Matrices

        MathSnippet(
            id: "matrix-2x2",
            title: "2 × 2 matrix",
            category: .matrices,
            latex: "\\begin{pmatrix} \(MathSnippet.placeholder) & \\\\ & \\end{pmatrix}",
            keywords: ["matrix", "2x2", "pmatrix", "array"]
        ),
        MathSnippet(
            id: "matrix-3x3",
            title: "3 × 3 matrix",
            category: .matrices,
            latex: "\\begin{pmatrix} \(MathSnippet.placeholder) & & \\\\ & & \\\\ & & \\end{pmatrix}",
            keywords: ["matrix", "3x3", "pmatrix", "array"]
        ),
        MathSnippet(
            id: "determinant",
            title: "Determinant",
            category: .matrices,
            latex: "\\det(A) = \(MathSnippet.placeholder)",
            keywords: ["determinant", "det", "matrix"]
        ),
        MathSnippet(
            id: "inverse-matrix",
            title: "Inverse matrix",
            category: .matrices,
            latex: "A^{-1} = \\frac{1}{\\det(A)} \\, \\mathrm{adj}(A)",
            keywords: ["inverse", "matrix", "adjugate", "adj"]
        ),
        MathSnippet(
            id: "identity-2x2",
            title: "2 × 2 identity",
            category: .matrices,
            latex: "I_2 = \\begin{pmatrix} 1 & 0 \\\\ 0 & 1 \\end{pmatrix}",
            keywords: ["identity", "matrix", "unit"]
        ),

        // MARK: Trigonometry

        MathSnippet(
            id: "pythagorean-identity",
            title: "Pythagorean identity",
            category: .trigonometry,
            latex: "\\sin^2\\theta + \\cos^2\\theta = 1",
            keywords: ["trig", "identity", "pythagorean", "sin cos"]
        ),
        MathSnippet(
            id: "double-angle-sin",
            title: "Double angle: sine",
            category: .trigonometry,
            latex: "\\sin(2\\theta) = 2\\sin\\theta\\cos\\theta",
            keywords: ["trig", "double angle", "sin", "identity"]
        ),
        MathSnippet(
            id: "double-angle-cos",
            title: "Double angle: cosine",
            category: .trigonometry,
            latex: "\\cos(2\\theta) = \\cos^2\\theta - \\sin^2\\theta",
            keywords: ["trig", "double angle", "cos", "identity"]
        ),
        MathSnippet(
            id: "compound-angle-sin",
            title: "Compound angle: sine",
            category: .trigonometry,
            latex: "\\sin(\\alpha \\pm \\beta) = \\sin\\alpha\\cos\\beta \\pm \\cos\\alpha\\sin\\beta",
            keywords: ["trig", "compound angle", "addition", "sin"]
        ),
        MathSnippet(
            id: "general-solution",
            title: "General solution",
            category: .trigonometry,
            latex: "\\theta = \(MathSnippet.placeholder) + 2k\\pi",
            keywords: ["trig", "general solution", "period", "equation"]
        ),
        MathSnippet(
            id: "auxiliary-angle",
            title: "Auxiliary angle",
            category: .trigonometry,
            latex: "a\\sin x + b\\cos x = R\\sin(x + \\alpha)",
            keywords: ["trig", "auxiliary angle", "harmonic", "amplitude"]
        ),
        MathSnippet(
            id: "reciprocal-identity",
            title: "Reciprocal identity",
            category: .trigonometry,
            latex: "\\sec\\theta = \\frac{1}{\\cos\\theta}",
            keywords: ["trig", "sec", "reciprocal", "identity"]
        ),

        // MARK: Proof and sets

        MathSnippet(
            id: "implies",
            title: "Implies",
            category: .proof,
            latex: "\\Rightarrow \(MathSnippet.placeholder)",
            keywords: ["implies", "therefore", "logic", "proof"]
        ),
        MathSnippet(
            id: "iff",
            title: "If and only if",
            category: .proof,
            latex: "\\iff \(MathSnippet.placeholder)",
            keywords: ["iff", "equivalence", "logic", "proof"]
        ),
        MathSnippet(
            id: "for-all",
            title: "For all",
            category: .proof,
            latex: "\\forall \(MathSnippet.placeholder)",
            keywords: ["forall", "quantifier", "logic", "proof"]
        ),
        MathSnippet(
            id: "element-real",
            title: "Element of the reals",
            category: .proof,
            latex: "\(MathSnippet.placeholder) \\in \\mathbb{R}",
            keywords: ["real", "reals", "element", "set", "domain"]
        ),
        MathSnippet(
            id: "element-integer",
            title: "Element of the integers",
            category: .proof,
            latex: "\(MathSnippet.placeholder) \\in \\mathbb{Z}",
            keywords: ["integer", "integers", "element", "set"]
        ),
        MathSnippet(
            id: "element-rational",
            title: "Element of the rationals",
            category: .proof,
            latex: "\(MathSnippet.placeholder) \\in \\mathbb{Q}",
            keywords: ["rational", "fraction", "element", "set"]
        ),
        MathSnippet(
            id: "element-complex",
            title: "Element of the complex numbers",
            category: .proof,
            latex: "\(MathSnippet.placeholder) \\in \\mathbb{C}",
            keywords: ["complex", "element", "set", "imaginary"]
        ),

        // MARK: Statistics

        MathSnippet(
            id: "normal-distribution",
            title: "Normal distribution",
            category: .statistics,
            latex: "X \\sim N(\\mu, \\sigma^2)",
            keywords: ["normal", "distribution", "gaussian", "mean", "variance"]
        ),
        MathSnippet(
            id: "binomial-distribution",
            title: "Binomial distribution",
            category: .statistics,
            latex: "X \\sim \\mathrm{Bin}(n, p)",
            keywords: ["binomial", "distribution", "trials", "probability"]
        ),
        MathSnippet(
            id: "z-score",
            title: "z-score",
            category: .statistics,
            latex: "z = \\frac{x - \\mu}{\\sigma}",
            keywords: ["z score", "standardise", "standardize", "normal"]
        ),
        MathSnippet(
            id: "confidence-interval",
            title: "Confidence interval",
            category: .statistics,
            latex: "\\bar{x} \\pm z^* \\frac{\\sigma}{\\sqrt{n}}",
            keywords: ["confidence interval", "ci", "mean", "margin error"]
        ),
        MathSnippet(
            id: "sample-mean",
            title: "Sample mean",
            category: .statistics,
            latex: "\\bar{x} = \\frac{1}{n}\\sum_{i=1}^{n} x_i",
            keywords: ["mean", "average", "sample", "x bar"]
        ),
        MathSnippet(
            id: "standard-deviation",
            title: "Standard deviation",
            category: .statistics,
            latex: "\\sigma = \\sqrt{\\frac{\\sum (x_i - \\bar{x})^2}{n}}",
            keywords: ["standard deviation", "sigma", "spread", "variance"]
        ),
        MathSnippet(
            id: "probability",
            title: "Probability",
            category: .statistics,
            latex: "P(\(MathSnippet.placeholder))",
            keywords: ["probability", "chance", "event"]
        ),
    ]

    public static func snippets(in category: MathSnippetCategory) -> [MathSnippet] {
        all.filter { $0.category == category }
    }

    public static func snippet(id: String) -> MathSnippet? {
        all.first { $0.id == id }
    }

    /// Case- and diacritic-insensitive search over titles, topics, keywords,
    /// and the LaTeX itself. Every whitespace-separated term must match.
    public static func search(_ query: String) -> [MathSnippet] {
        let terms = query
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        guard !terms.isEmpty else { return all }
        return all.filter { snippet in
            let haystack = ([snippet.title, snippet.category.title] + snippet.keywords + [snippet.latex])
                .joined(separator: " ")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            return terms.allSatisfy { haystack.contains($0) }
        }
    }
}

// MARK: - Math context

public enum MathContext: Equatable, Sendable {
    case prose
    case inline
    case display
}

/// Answers whether a caret is already inside `$...$` or `$$...$$`, so inserted
/// LaTeX is not wrapped in a second set of delimiters.
public enum MathContextDetector {
    public static func context(in text: String, atUTF16Offset offset: Int) -> MathContext {
        let ns = text as NSString
        let safeOffset = min(max(0, offset), ns.length)
        let lineRange = ns.lineRange(for: NSRange(location: safeOffset, length: 0))
        let caret = safeOffset - lineRange.location
        let line = ns.substring(with: lineRange) as NSString

        // Multi-line display blocks opened on an earlier line.
        var displayOpen = false
        var cursor = 0
        while cursor < lineRange.location {
            let range = ns.lineRange(for: NSRange(location: cursor, length: 0))
            let trimmed = ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            if displayOpen {
                if trimmed == "$$" { displayOpen = false }
            } else if trimmed == "$$" {
                displayOpen = true
            } else if trimmed.hasPrefix("$$"), !trimmed.hasSuffix("$$") {
                displayOpen = true
            }
            let next = NSMaxRange(range)
            guard next > cursor else { break }
            cursor = next
        }

        if displayOpen {
            if let close = firstRange(of: "$$", in: line), close.location + 2 <= caret {
                return .prose
            }
            return .display
        }

        // A display block that opens on the caret's line.
        let opener = firstNonWhitespaceIndex(in: line)
        if opener + 1 < line.length,
           line.character(at: opener) == dollar,
           line.character(at: opener + 1) == dollar,
           caret > opener + 1 {
            let searchStart = opener + 2
            let searchRange = NSRange(location: searchStart, length: line.length - searchStart)
            let closing = line.range(of: "$$", options: [], range: searchRange)
            if closing.location == NSNotFound {
                return .display
            }
            if caret < closing.location + 2 {
                return .display
            }
        }

        // Inline math: an odd number of unescaped single-dollar delimiters
        // before the caret on this line.
        var dollars = 0
        var index = 0
        while index < caret {
            let character = line.character(at: index)
            if character == backslash {
                index += 2
                continue
            }
            if character == dollar {
                if index + 1 < line.length, line.character(at: index + 1) == dollar {
                    index += 2
                    continue
                }
                dollars += 1
            }
            index += 1
        }
        return dollars.isMultiple(of: 2) ? .prose : .inline
    }

    private static let dollar = UInt16(UnicodeScalar("$").value)
    private static let backslash = UInt16(UnicodeScalar("\\").value)

    private static func firstRange(of needle: String, in text: NSString) -> NSRange? {
        let range = text.range(of: needle)
        return range.location == NSNotFound ? nil : range
    }

    private static func firstNonWhitespaceIndex(in text: NSString) -> Int {
        var index = 0
        while index < text.length {
            let character = text.character(at: index)
            if character != 32, character != 9, character != 10, character != 13 {
                return index
            }
            index += 1
        }
        return text.length
    }
}

// MARK: - Insertion planning

public struct MathInsertionPlan: Equatable, Sendable {
    public let text: String
    /// Selection to apply after the text is inserted, in UTF-16 units.
    public let selection: NSRange

    public init(text: String, selection: NSRange) {
        self.text = text
        self.selection = selection
    }
}

public enum MathInsertionPlanner {
    /// Wraps the selection (or a placeholder space) in inline math. Returns
    /// `nil` when the caret is already inside math.
    public static func inlineMath(selection: String?, context: MathContext) -> MathInsertionPlan? {
        guard context == .prose else { return nil }
        let content = inlineContent(from: selection)
        if content.isEmpty {
            // Select the inner space so the first keystroke replaces it,
            // leaving `$x$` instead of `$x $`.
            return MathInsertionPlan(
                text: "$ $",
                selection: NSRange(location: 1, length: 1)
            )
        }
        let text = "$\(content)$"
        return MathInsertionPlan(
            text: text,
            selection: NSRange(location: 1 + utf16Length(content), length: 0)
        )
    }

    /// Inserts a `$$...$$` block. When the caret is mid-line, newlines are
    /// added so the block still starts and ends on its own lines.
    public static func displayMath(
        selection: String?,
        leadingNewline: Bool,
        trailingNewline: Bool
    ) -> MathInsertionPlan {
        let content = (selection ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var text = "$$\n\(content)\n$$"
        var caret = 3 + utf16Length(content)
        if leadingNewline {
            text = "\n" + text
            caret += 1
        }
        if trailingNewline {
            text += "\n"
        }
        return MathInsertionPlan(
            text: text,
            selection: NSRange(location: caret, length: 0)
        )
    }

    /// Inserts a catalog snippet. In prose the snippet is wrapped in `$...$`;
    /// inside math it is inserted bare. A selection fills the `$0` slot.
    public static func snippet(
        _ snippet: MathSnippet,
        selection: String?,
        context: MathContext
    ) -> MathInsertionPlan {
        let selected = (selection ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var body = snippet.latex
        var caret: Int

        if let marker = body.range(of: MathSnippet.placeholder) {
            let prefix = String(body[..<marker.lowerBound])
            let suffix = String(body[marker.upperBound...])
            if selected.isEmpty {
                caret = utf16Length(prefix)
                body = prefix + suffix
            } else {
                caret = utf16Length(prefix + selected)
                body = prefix + selected + suffix
            }
        } else {
            caret = utf16Length(body)
        }

        if context == .prose {
            body = "$\(body)$"
            caret += 1
        }

        return MathInsertionPlan(
            text: body,
            selection: NSRange(location: caret, length: 0)
        )
    }

    private static func inlineContent(from selection: String?) -> String {
        (selection ?? "")
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    private static func utf16Length(_ text: String) -> Int {
        (text as NSString).length
    }
}
