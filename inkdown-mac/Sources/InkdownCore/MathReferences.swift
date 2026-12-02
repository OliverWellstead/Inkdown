import Foundation

/// A labelled display equation that can be referenced from any other note.
/// Labels use `\label{...}` inside `$$ ... $$`; `\tag{...}` is accepted too.
public struct MathReference: Identifiable, Equatable, Sendable {
    public var id: String { "\(documentID.uuidString)-\(label)" }
    public var documentID: UUID
    public var noteTitle: String
    public var label: String
    public var latex: String

    public init(documentID: UUID, noteTitle: String, label: String, latex: String) {
        self.documentID = documentID
        self.noteTitle = noteTitle
        self.label = label
        self.latex = latex
    }
}

public enum MathReferenceIndex {
    public static func collect(from documents: [CanvasDocument]) -> [MathReference] {
        var references: [MathReference] = []
        let labelRegex = try? NSRegularExpression(pattern: "\\\\(?:label|tag)\\{([^}]+)\\}")
        for document in documents {
            for item in document.paragraphs {
                guard let markdown = item.paragraph?.markdown else { continue }
                let blocks = MarkdownParser.parse(markdown)
                for block in blocks {
                    guard case .math(let latex) = block else { continue }
                    let range = NSRange(location: 0, length: (latex as NSString).length)
                    for match in labelRegex?.matches(in: latex, range: range) ?? [] {
                        guard match.numberOfRanges > 1,
                              let labelRange = Range(match.range(at: 1), in: latex) else { continue }
                        let label = String(latex[labelRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !label.isEmpty else { continue }
                        references.append(MathReference(
                            documentID: document.id,
                            noteTitle: document.title,
                            label: label,
                            latex: latex.trimmingCharacters(in: .whitespacesAndNewlines)
                        ))
                    }
                }
            }
        }
        return references.sorted {
            $0.noteTitle.localizedStandardCompare($1.noteTitle) == .orderedAscending
        }
    }

    /// Replaces `\ref{label}` with a readable equation reference. Unresolved
    /// labels are left untouched so equations can be written before their
    /// targets exist.
    public static func resolvingReferences(in source: String, references: [MathReference]) -> String {
        guard source.contains("\\ref{") else { return source }
        var output = source
        for reference in references {
            output = output.replacingOccurrences(
                of: "\\ref{\(reference.label)}",
                with: "Eq. \(reference.noteTitle) · \(reference.label)"
            )
        }
        return output
    }
}
