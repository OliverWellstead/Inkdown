//! Line-based LCS diff for version history.
//!
//! The 1,500-line cap mirrors the macOS edition: a pathological multi-megabyte
//! note must not allocate a quadratic table. Beyond it the first 1,500 lines
//! are compared and the rest is reported as unchanged.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DiffKind {
    Equal,
    Added,
    Removed,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DiffLine {
    pub id: usize,
    pub kind: DiffKind,
    pub text: String,
}

pub const MAXIMUM_LINES: usize = 1_500;

/// Compare two texts line by line, oldest first.
pub fn lines(old: &str, new: &str) -> Vec<DiffLine> {
    let mut old_lines: Vec<&str> = old.split('\n').collect();
    let mut new_lines: Vec<&str> = new.split('\n').collect();
    let old_truncated = old_lines.len() > MAXIMUM_LINES;
    let new_truncated = new_lines.len() > MAXIMUM_LINES;
    if old_truncated {
        old_lines.truncate(MAXIMUM_LINES);
    }
    if new_truncated {
        new_lines.truncate(MAXIMUM_LINES);
    }

    let rows = old_lines.len();
    let columns = new_lines.len();
    let mut table = vec![vec![0u32; columns + 1]; rows + 1];
    for i in (0..rows).rev() {
        for j in (0..columns).rev() {
            table[i][j] = if old_lines[i] == new_lines[j] {
                table[i + 1][j + 1] + 1
            } else {
                table[i + 1][j].max(table[i][j + 1])
            };
        }
    }

    let mut output = Vec::with_capacity(rows + columns);
    let mut i = 0;
    let mut j = 0;
    while i < rows && j < columns {
        if old_lines[i] == new_lines[j] {
            output.push(DiffLine {
                id: output.len(),
                kind: DiffKind::Equal,
                text: old_lines[i].to_string(),
            });
            i += 1;
            j += 1;
        } else if table[i + 1][j] >= table[i][j + 1] {
            output.push(DiffLine {
                id: output.len(),
                kind: DiffKind::Removed,
                text: old_lines[i].to_string(),
            });
            i += 1;
        } else {
            output.push(DiffLine {
                id: output.len(),
                kind: DiffKind::Added,
                text: new_lines[j].to_string(),
            });
            j += 1;
        }
    }
    while i < rows {
        output.push(DiffLine {
            id: output.len(),
            kind: DiffKind::Removed,
            text: old_lines[i].to_string(),
        });
        i += 1;
    }
    while j < columns {
        output.push(DiffLine {
            id: output.len(),
            kind: DiffKind::Added,
            text: new_lines[j].to_string(),
        });
        j += 1;
    }
    if old_truncated || new_truncated {
        output.push(DiffLine {
            id: output.len(),
            kind: DiffKind::Equal,
            text: format!("… comparison limited to the first {MAXIMUM_LINES} lines"),
        });
    }
    output
}

/// Number of added and removed lines in a diff.
pub fn summary(lines: &[DiffLine]) -> (usize, usize) {
    let added = lines
        .iter()
        .filter(|line| line.kind == DiffKind::Added)
        .count();
    let removed = lines
        .iter()
        .filter(|line| line.kind == DiffKind::Removed)
        .count();
    (added, removed)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unchanged_text_is_all_equal() {
        let result = lines("alpha\nbeta", "alpha\nbeta");
        assert_eq!(result.len(), 2);
        assert!(result.iter().all(|line| line.kind == DiffKind::Equal));
        assert_eq!(summary(&result), (0, 0));
    }

    #[test]
    fn marks_insertions_and_removals() {
        let result = lines("one\ntwo\nthree", "one\nTWO\nthree\nfour");
        assert_eq!(
            result
                .iter()
                .map(|line| (line.kind, line.text.as_str()))
                .collect::<Vec<_>>(),
            vec![
                (DiffKind::Equal, "one"),
                (DiffKind::Removed, "two"),
                (DiffKind::Added, "TWO"),
                (DiffKind::Equal, "three"),
                (DiffKind::Added, "four"),
            ]
        );
        assert_eq!(summary(&result), (2, 1));
    }

    #[test]
    fn trailing_newline_is_a_line() {
        let result = lines("alpha", "alpha\n");
        assert_eq!(result.last().map(|line| line.kind), Some(DiffKind::Added));
        assert_eq!(result.last().map(|line| line.text.as_str()), Some(""));
    }

    #[test]
    fn caps_pathological_notes() {
        let old = (0..MAXIMUM_LINES + 20)
            .map(|index| format!("line {index}"))
            .collect::<Vec<_>>()
            .join("\n");
        let new = format!("{old}\nchanged").replace("line 1499", "changed line");
        let result = lines(&old, &new);
        assert!(result.last().unwrap().text.contains("comparison limited"));
        assert_eq!(
            result
                .iter()
                .filter(|line| line.kind == DiffKind::Added)
                .count(),
            1
        );
        assert_eq!(
            result
                .iter()
                .filter(|line| line.kind == DiffKind::Removed)
                .count(),
            1
        );
    }
}
