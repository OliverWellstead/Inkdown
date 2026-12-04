import Foundation

/// One path reported by `git status --porcelain=v1`.
public struct CodeGitChange: Identifiable, Hashable, Sendable {
    public let path: String
    public let indexStatus: String
    public let workTreeStatus: String

    public init(path: String, indexStatus: String, workTreeStatus: String) {
        self.path = path
        self.indexStatus = indexStatus
        self.workTreeStatus = workTreeStatus
    }

    public var id: String {
        "\(path):\(indexStatus)\(workTreeStatus)"
    }

    public var isUntracked: Bool {
        indexStatus == "?"
    }

    public var isStaged: Bool {
        indexStatus != " " && indexStatus != "?"
    }

    /// The two-letter porcelain code, or `??` for an untracked file.
    public var statusCode: String {
        isUntracked ? "??" : "\(indexStatus)\(workTreeStatus)"
    }

    /// A short badge for the change list. Working-tree and staged spaces
    /// collapse so a single modified mark stays readable.
    public var badgeText: String {
        if isUntracked { return "??" }
        let raw = "\(indexStatus)\(workTreeStatus)"
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "•" : trimmed
    }

    public var statusText: String {
        if isUntracked { return "Untracked" }
        if indexStatus != " ", workTreeStatus != " " {
            return "Staged and unstaged"
        }
        if isStaged {
            return "Staged \(CodeGitStatus.label(for: indexStatus))"
        }
        return CodeGitStatus.label(for: workTreeStatus)
    }
}

/// Parses porcelain v1 status output into changed paths.
///
/// The parser handles ordinary lines (` M path`), untracked files (`?? path`),
/// and renames or copies (`R  old -> new`). It keeps the new path, so a rename
/// opens the file that exists in the working tree.
public enum CodeGitStatus {
    public static func parse(_ output: String) -> [CodeGitChange] {
        var changes: [CodeGitChange] = []

        for line in output.split(separator: "\n", omittingEmptySubsequences: true) {
            guard line.count >= 4 else { continue }
            let index = String(line[line.startIndex])
            let workTreeIndex = line.index(after: line.startIndex)
            let workTree = String(line[workTreeIndex])
            // Porcelain v1 always writes two status columns and one space
            // before the path, so the first status column can itself be a space.
            let pathStart = line.index(line.startIndex, offsetBy: 3)
            guard pathStart < line.endIndex else { continue }

            var path = String(line[pathStart...])
            if let arrow = path.range(of: " -> ") {
                path = String(path[arrow.upperBound...])
            }
            guard !path.isEmpty else { continue }

            changes.append(
                CodeGitChange(
                    path: path,
                    indexStatus: index,
                    workTreeStatus: workTree
                )
            )
        }

        return changes
    }

    static func label(for status: String) -> String {
        switch status {
        case "M": return "Modified"
        case "A": return "Added"
        case "D": return "Deleted"
        case "R": return "Renamed"
        case "C": return "Copied"
        case "U": return "Conflicted"
        default: return "Changed"
        }
    }
}
