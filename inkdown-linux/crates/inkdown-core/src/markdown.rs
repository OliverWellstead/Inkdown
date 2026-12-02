//! Markdown parsing for Inkdown notes.
//!
//! The parser covers the dialect used by the macOS edition: headings, lists
//! and tasks, quotes and callouts, fenced code, tables, images and embeds,
//! display mathematics, wiki links and the inline emphasis family. It is
//! deliberately dependency-free and never fails: unsupported input stays
//! visible as text.

use std::collections::BTreeMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Alignment {
    Left,
    Center,
    Right,
}

#[derive(Clone, Debug, PartialEq)]
pub struct ListItem {
    pub text: String,
    pub checked: Option<bool>,
    pub level: usize,
    pub number: Option<usize>,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Block {
    Heading { level: usize, text: String },
    Paragraph(String),
    BulletList(Vec<ListItem>),
    OrderedList(Vec<ListItem>),
    Quote(String),
    Callout { kind: String, title: String, text: String, collapsed: bool },
    Code { language: Option<String>, content: String },
    Rule,
    Math(String),
    Table { headers: Vec<String>, alignments: Vec<Alignment>, rows: Vec<Vec<String>>, raw: String },
    Image { alt: String, source: String },
    Embed(String),
    Mermaid(String),
    Html(String),
    Footnote { id: String, text: String },
}

#[derive(Clone, Debug, PartialEq)]
pub enum Inline {
    Text(String),
    Emphasis(Vec<Inline>),
    Strong(Vec<Inline>),
    Strike(Vec<Inline>),
    Highlight(Vec<Inline>),
    Code(String),
    Math(String),
    Link { text: Vec<Inline>, destination: String },
    Wiki { target: String, alias: Option<String> },
    Image { alt: String, source: String },
    FootnoteRef(String),
}

/// Removes Obsidian-style `%%` comments, but only when a closing marker exists
/// in the same paragraph so a half-typed marker cannot hide the rest of a note.
pub fn removing_comments(source: &str) -> String {
    let mut output = String::with_capacity(source.len());
    let mut paragraph_start = 0;
    let mut index = 0;
    while index < source.len() {
        // Advance by whole characters: byte-stepping into a multi-byte
        // character would panic when slicing at a non-char boundary.
        let Some(character) = source[index..].chars().next() else { break };
        if character == '%' && source[index..].starts_with("%%") {
            let rest = &source[index + 2..];
            if let Some(close) = rest.find("%%") {
                // Only treat it as a comment when no blank line intervenes.
                let inner = &rest[..close];
                if !inner.contains("\n\n") {
                    output.push_str(&source[paragraph_start..index]);
                    index += 2 + close + 2;
                    paragraph_start = index;
                    continue;
                }
            }
        }
        index += character.len_utf8();
    }
    output.push_str(&source[paragraph_start..]);
    output
}

pub fn parse(source: &str) -> Vec<Block> {
    let normalized = removing_comments(source)
        .replace("\r\n", "\n")
        .replace('\r', "\n");
    let lines: Vec<&str> = normalized.split('\n').collect();
    let mut blocks = Vec::new();
    let mut index = 0;

    while index < lines.len() {
        let line = lines[index];
        let trimmed = line.trim_end();

        if trimmed.trim().is_empty() {
            index += 1;
            continue;
        }

        // Fenced code and Mermaid.
        if let Some(fence) = trimmed.trim_start().strip_prefix("```").or_else(|| trimmed.trim_start().strip_prefix("~~~")) {
            let marker = if trimmed.trim_start().starts_with("```") { "```" } else { "~~~" };
            let language = fence.trim();
            let mut content = Vec::new();
            index += 1;
            while index < lines.len() && !lines[index].trim_start().starts_with(marker) {
                content.push(lines[index]);
                index += 1;
            }
            if index < lines.len() {
                index += 1;
            }
            let content = content.join("\n");
            if language.eq_ignore_ascii_case("mermaid") {
                blocks.push(Block::Mermaid(content));
            } else {
                blocks.push(Block::Code {
                    language: if language.is_empty() { None } else { Some(language.to_string()) },
                    content,
                });
            }
            continue;
        }

        // Display mathematics, possibly on one line.
        if trimmed.trim_start().starts_with("$$") {
            let after = trimmed.trim_start()[2..].to_string();
            if let Some(inner) = after.strip_suffix("$$") {
                if !inner.trim().is_empty() {
                    blocks.push(Block::Math(inner.trim().to_string()));
                    index += 1;
                    continue;
                }
            }
            let mut content = Vec::new();
            if !after.trim().is_empty() {
                content.push(after);
            }
            index += 1;
            while index < lines.len() && !lines[index].trim_end().ends_with("$$") {
                content.push(lines[index].to_string());
                index += 1;
            }
            if index < lines.len() {
                let last = lines[index].trim_end();
                let inner = last.strip_suffix("$$").unwrap_or(last);
                if !inner.trim().is_empty() {
                    content.push(inner.to_string());
                }
                index += 1;
            }
            blocks.push(Block::Math(content.join("\n").trim().to_string()));
            continue;
        }

        // Footnote definition, including indented continuation lines.
        if let Some(rest) = trimmed.strip_prefix("[^") {
            if let Some(close) = rest.find("]:") {
                let id = rest[..close].trim().to_string();
                if !id.is_empty() {
                    let mut text = vec![rest[close + 2..].trim().to_string()];
                    index += 1;
                    while index < lines.len() {
                        let candidate = lines[index];
                        if candidate.starts_with("  ") || candidate.starts_with('\t') {
                            text.push(candidate.trim().to_string());
                            index += 1;
                        } else {
                            break;
                        }
                    }
                    blocks.push(Block::Footnote {
                        id,
                        text: text
                            .into_iter()
                            .filter(|line| !line.is_empty())
                            .collect::<Vec<_>>()
                            .join("\n"),
                    });
                    continue;
                }
            }
        }

        // ATX headings: remove a closing sequence only when spaced.
        if let Some((level, text)) = parse_heading(trimmed) {
            blocks.push(Block::Heading { level, text });
            index += 1;
            continue;
        }

        // Thematic break.
        let compact = trimmed.trim();
        if compact.len() >= 3
            && (compact.chars().all(|c| c == '-')
                || compact.chars().all(|c| c == '*')
                || compact.chars().all(|c| c == '_'))
        {
            blocks.push(Block::Rule);
            index += 1;
            continue;
        }

        // Blockquote and callouts.
        if trimmed.trim_start().starts_with('>') {
            let mut quoted = Vec::new();
            while index < lines.len() {
                let candidate = lines[index].trim_start();
                if let Some(rest) = candidate.strip_prefix('>') {
                    quoted.push(rest.strip_prefix(' ').unwrap_or(rest).to_string());
                    index += 1;
                } else if candidate.is_empty() {
                    break;
                } else {
                    break;
                }
            }
            if let Some(callout) = parse_callout(&quoted) {
                blocks.push(callout);
            } else {
                blocks.push(Block::Quote(quoted.join("\n").trim().to_string()));
            }
            continue;
        }

        // Lists.
        if let Some(item) = parse_list_item(line) {
            let ordered = item.number.is_some();
            let mut items = Vec::new();
            let mut current = item;
            loop {
                items.push(current);
                if index + 1 >= lines.len() {
                    index += 1;
                    break;
                }
                let next = lines[index + 1];
                if next.trim().is_empty() {
                    // A blank line ends the list unless another item of the same
                    // kind follows. An ordered item after bullets (or the other
                    // way round) starts a new list instead of joining this one.
                    if index + 2 < lines.len() {
                        if let Some(next_item) = parse_list_item(lines[index + 2]) {
                            if next_item.number.is_some() == ordered {
                                index += 2;
                                current = next_item;
                                continue;
                            }
                        }
                    }
                    index += 1;
                    break;
                }
                let Some(next_item) = parse_list_item(next) else {
                    index += 1;
                    break;
                };
                if next_item.number.is_some() != ordered && !next_item.text.is_empty() {
                    index += 1;
                    break;
                }
                index += 1;
                current = next_item;
            }
            if ordered {
                blocks.push(Block::OrderedList(items));
            } else {
                blocks.push(Block::BulletList(items));
            }
            continue;
        }

        // Tables.
        if index + 1 < lines.len() && looks_like_table_header(trimmed) && looks_like_table_divider(lines[index + 1]) {
            let headers = split_table_row(trimmed);
            let alignments = parse_alignments(lines[index + 1]);
            let raw_header = trimmed.to_string();
            let raw_divider = lines[index + 1].trim().to_string();
            index += 2;
            let mut rows = Vec::new();
            let mut raw_rows = Vec::new();
            while index < lines.len() && lines[index].contains('|') && !lines[index].trim().is_empty() {
                let mut row = split_table_row(lines[index]);
                row.resize(headers.len(), String::new());
                raw_rows.push(lines[index].trim().to_string());
                rows.push(row);
                index += 1;
            }
            let raw = std::iter::once(raw_header)
                .chain(std::iter::once(raw_divider))
                .chain(raw_rows)
                .collect::<Vec<_>>()
                .join("\n");
            blocks.push(Block::Table { headers, alignments, rows, raw });
            continue;
        }

        // Standalone images and embeds.
        if let Some((alt, source)) = parse_standalone_image(trimmed) {
            blocks.push(Block::Image { alt, source });
            index += 1;
            continue;
        }
        if let Some(embed) = parse_embed(trimmed) {
            blocks.push(Block::Embed(embed));
            index += 1;
            continue;
        }

        // HTML blocks run until a blank line; they are shown as inert source.
        if trimmed.trim_start().starts_with('<')
            && !trimmed.trim_start().starts_with("<http")
            && !trimmed.trim_start().starts_with("<mailto")
        {
            let mut content = Vec::new();
            while index < lines.len() && !lines[index].trim().is_empty() {
                content.push(lines[index]);
                index += 1;
            }
            blocks.push(Block::Html(content.join("\n")));
            continue;
        }

        // Paragraph: merge consecutive lines until a blank or another block.
        let mut content = Vec::new();
        while index < lines.len() {
            let candidate = lines[index];
            if candidate.trim().is_empty() {
                break;
            }
            if !content.is_empty()
                && (parse_heading(candidate).is_some()
                    || candidate.trim_start().starts_with("```")
                    || candidate.trim_start().starts_with("~~~")
                    || candidate.trim_start().starts_with("$$")
                    || candidate.trim_start().starts_with('>')
                    || parse_list_item(candidate).is_some()
                    || (index + 1 < lines.len() && looks_like_table_header(candidate.trim_end()) && looks_like_table_divider(lines[index + 1])))
            {
                break;
            }
            content.push(candidate.trim_end());
            index += 1;
        }
        let paragraph = content.join("\n");
        if !paragraph.trim().is_empty() {
            blocks.push(Block::Paragraph(paragraph));
        }
    }

    blocks
}

fn parse_heading(line: &str) -> Option<(usize, String)> {
    let trimmed = line.trim_start();
    let hashes = trimmed.chars().take_while(|c| *c == '#').count();
    if hashes == 0 || hashes > 6 {
        return None;
    }
    let rest = &trimmed[hashes..];
    if !rest.is_empty() && !rest.starts_with(' ') {
        return None;
    }
    let mut text = rest.trim().to_string();
    // CommonMark closing sequence: only remove when preceded by whitespace.
    let without_trailing = text.trim_end_matches('#');
    if without_trailing.len() < text.len()
        && (without_trailing.ends_with(' ') || without_trailing.is_empty())
    {
        text = without_trailing.trim_end().to_string();
    }
    Some((hashes, text))
}

fn parse_callout(lines: &[String]) -> Option<Block> {
    let first = lines.first()?.trim();
    let rest = first.strip_prefix("[!")?;
    let closing = rest.find(']')?;
    let kind = rest[..closing].trim().to_lowercase();
    if kind.is_empty() {
        return None;
    }
    let title = rest[closing + 1..].trim().to_string();
    let title = if title.is_empty() {
        let mut chars = kind.chars();
        match chars.next() {
            Some(first) => first.to_uppercase().collect::<String>() + chars.as_str(),
            None => kind.clone(),
        }
    } else {
        title
    };
    let text = lines.iter().skip(1).cloned().collect::<Vec<_>>().join("\n");
    let collapsed = text.trim() == "-" || text.trim() == "+";
    Some(Block::Callout {
        kind,
        title,
        text: if collapsed { String::new() } else { text.trim().to_string() },
        collapsed,
    })
}

fn parse_list_item(line: &str) -> Option<ListItem> {
    let expanded = line.replace('\t', "    ");
    let indent = expanded.chars().take_while(|c| *c == ' ').count();
    if indent > 12 {
        return None;
    }
    let content = &expanded[indent..];
    let (number, rest) = if let Some(rest) = content.strip_prefix("- ")
        .or_else(|| content.strip_prefix("* "))
        .or_else(|| content.strip_prefix("+ "))
    {
        (None, rest)
    } else {
        let digits = content.chars().take_while(|c| c.is_ascii_digit()).count();
        if digits == 0 || digits > 3 {
            return None;
        }
        let after = &content[digits..];
        let rest = after.strip_prefix(". ").or_else(|| after.strip_prefix(") "))?;
        (Some(content[..digits].parse::<usize>().ok()?), rest)
    };

    let trimmed = rest.trim_start();
    let (checked, text) = if let Some(inner) = trimmed.strip_prefix("[ ]") {
        (Some(false), inner.trim_start())
    } else if let Some(inner) = trimmed.strip_prefix("[x]").or_else(|| trimmed.strip_prefix("[X]")) {
        (Some(true), inner.trim_start())
    } else {
        (None, trimmed)
    };
    Some(ListItem {
        text: text.to_string(),
        checked,
        level: indent / 2,
        number,
    })
}

fn looks_like_table_header(line: &str) -> bool {
    line.contains('|') && !line.trim_start().starts_with("```")
}

fn looks_like_table_divider(line: &str) -> bool {
    let cells: Vec<&str> = line.trim().trim_matches('|').split('|').collect();
    if cells.is_empty() {
        return false;
    }
    cells.iter().all(|cell| {
        let cell = cell.trim();
        let trimmed = cell.trim_start_matches(':').trim_end_matches(':');
        !trimmed.is_empty() && trimmed.chars().all(|c| c == '-')
    })
}

fn split_table_row(line: &str) -> Vec<String> {
    let line = line.trim();
    let line = line.strip_prefix('|').unwrap_or(line);
    let line = line.strip_suffix('|').unwrap_or(line);
    let mut cells = Vec::new();
    let mut field = String::new();
    let mut escaped = false;
    for character in line.chars() {
        if escaped {
            field.push(character);
            escaped = false;
        } else if character == '\\' {
            escaped = true;
        } else if character == '|' {
            cells.push(field.trim().to_string());
            field.clear();
        } else {
            field.push(character);
        }
    }
    cells.push(field.trim().to_string());
    cells
}

fn parse_alignments(line: &str) -> Vec<Alignment> {
    split_table_row(line)
        .into_iter()
        .map(|cell| {
            let cell = cell.trim();
            match (cell.starts_with(':'), cell.ends_with(':')) {
                (true, true) => Alignment::Center,
                (false, true) => Alignment::Right,
                _ => Alignment::Left,
            }
        })
        .collect()
}

fn parse_standalone_image(line: &str) -> Option<(String, String)> {
    let trimmed = line.trim();
    let rest = trimmed.strip_prefix("![")?;
    let closing = rest.find(']')?;
    let alt = rest[..closing].to_string();
    let after = rest[closing + 1..].trim_start();
    let destination = after.strip_prefix('(')?.strip_suffix(')')?;
    if destination.trim().is_empty() {
        return None;
    }
    Some((alt, destination.trim().to_string()))
}

fn parse_embed(line: &str) -> Option<String> {
    let trimmed = line.trim();
    if !trimmed.starts_with("![[") || !trimmed.ends_with("]]") {
        return None;
    }
    let inner = &trimmed[3..trimmed.len() - 2];
    if inner.is_empty() {
        return None;
    }
    Some(inner.split('|').next().unwrap_or(inner).to_string())
}

// ---------------------------------------------------------------------------
// Inline parsing
// ---------------------------------------------------------------------------

pub fn parse_inline(source: &str) -> Vec<Inline> {
    let chars: Vec<char> = source.chars().collect();
    let mut tokens = Vec::new();
    let mut index = 0;
    let mut text = String::new();

    macro_rules! flush {
        () => {
            if !text.is_empty() {
                tokens.push(Inline::Text(std::mem::take(&mut text)));
            }
        };
    }

    while index < chars.len() {
        let character = chars[index];

        if character == '\\' && index + 1 < chars.len() && chars[index + 1].is_ascii_punctuation() {
            text.push(chars[index + 1]);
            index += 2;
            continue;
        }

        if character == '`' {
            let mut run = 1;
            while index + run < chars.len() && chars[index + run] == '`' {
                run += 1;
            }
            let mut cursor = index + run;
            let mut found = None;
            while cursor < chars.len() {
                if chars[cursor] == '`' {
                    let mut closing = 1;
                    while cursor + closing < chars.len() && chars[cursor + closing] == '`' {
                        closing += 1;
                    }
                    if closing == run {
                        found = Some(cursor);
                        break;
                    }
                    cursor += closing;
                } else {
                    cursor += 1;
                }
            }
            if let Some(end) = found {
                flush!();
                tokens.push(Inline::Code(chars[index + run..end].iter().collect()));
                index = end + run;
                continue;
            }
            text.extend(std::iter::repeat('`').take(run));
            index += run;
            continue;
        }

        if character == '$' {
            let double = index + 1 < chars.len() && chars[index + 1] == '$';
            let delimiter = if double { 2 } else { 1 };
            if let Some(end) = find_unescaped(&chars, index + delimiter, '$', delimiter) {
                let content: String = chars[index + delimiter..end].iter().collect();
                if !content.trim().is_empty() {
                    flush!();
                    tokens.push(Inline::Math(content.trim().to_string()));
                    index = end + delimiter;
                    continue;
                }
            }
        }

        if character == '[' && index + 1 < chars.len() && chars[index + 1] == '^' {
            if let Some(end) = find_unescaped(&chars, index + 2, ']', 1) {
                let id: String = chars[index + 2..end].iter().collect();
                let followed_by_definition = chars.get(end + 1) == Some(&':');
                if !id.trim().is_empty() && !followed_by_definition {
                    flush!();
                    tokens.push(Inline::FootnoteRef(id.trim().to_string()));
                    index = end + 1;
                    continue;
                }
            }
        }

        if character == '[' || (character == '!' && index + 1 < chars.len() && chars[index + 1] == '[') {
            let image = character == '!';
            // Wiki embeds (`![[photo.png]]`) need their own branch: the generic
            // bracket scan below would stop at the first `]` and keep the
            // opening bracket in the target (`"[photo.png"`).
            if image && index + 2 < chars.len() && chars[index + 2] == '[' {
                if let Some(end) = find_sequence(&chars, index + 3, "]]" ) {
                    let inner: String = chars[index + 3..end].iter().collect();
                    let mut parts = inner.splitn(2, '|');
                    let target = parts.next().unwrap_or("").trim().to_string();
                    let alias = parts
                        .next()
                        .map(|value| value.trim().to_string())
                        .filter(|value| !value.is_empty());
                    if !target.is_empty() {
                        flush!();
                        tokens.push(Inline::Image { alt: alias.unwrap_or_default(), source: target });
                        index = end + 2;
                        continue;
                    }
                }
            }
            let start = if image { index + 2 } else { index + 1 };
            if !image && index + 1 < chars.len() && chars[index + 1] == '[' {
                if let Some(end) = find_sequence(&chars, start + 1, "]]") {
                    let inner: String = chars[start + 1..end].iter().collect();
                    flush!();
                    let mut parts = inner.splitn(2, '|');
                    let target = parts.next().unwrap_or("").trim().to_string();
                    let alias = parts.next().map(|s| s.trim().to_string()).filter(|s| !s.is_empty());
                    tokens.push(Inline::Wiki { target, alias });
                    index = end + 2;
                    continue;
                }
            }
            if let Some(end) = find_unescaped(&chars, start, ']', 1) {
                let label: String = chars[start..end].iter().collect();
                let after = end + 1;
                if after < chars.len() && chars[after] == '(' {
                    if let Some(close) = find_matching_paren(&chars, after) {
                        let destination: String = chars[after + 1..close].iter().collect();
                        let destination = destination
                            .split_whitespace()
                            .next()
                            .unwrap_or("")
                            .trim_matches(|c| c == '<' || c == '>')
                            .to_string();
                        flush!();
                        if image {
                            tokens.push(Inline::Image { alt: label, source: destination });
                        } else {
                            tokens.push(Inline::Link {
                                text: parse_inline(&label),
                                destination,
                            });
                        }
                        index = close + 1;
                        continue;
                    }
                }
            }
        }

        if character == '<' {
            if let Some(close) = chars[index..].iter().position(|c| *c == '>').map(|p| p + index) {
                let inner: String = chars[index + 1..close].iter().collect();
                if inner.starts_with("http://") || inner.starts_with("https://") || inner.starts_with("mailto:") {
                    flush!();
                    tokens.push(Inline::Link {
                        text: vec![Inline::Text(inner.clone())],
                        destination: inner,
                    });
                    index = close + 1;
                    continue;
                }
            }
        }

        if character == '*' || character == '_' || character == '~' || character == '=' {
            let run = 1 + chars[index..].iter().skip(1).take_while(|c| **c == character).count();
            let doubled = run >= 2;
            let width = if doubled { 2 } else { 1 };
            let valid_open = index + width < chars.len() && !chars[index + width].is_whitespace();
            if valid_open {
                if let Some(end) = find_closing_run(&chars, index + width, character, width) {
                    if end > index + width {
                        flush!();
                        let inner: String = chars[index + width..end].iter().collect();
                        let children = parse_inline(&inner);
                        tokens.push(match (character, doubled) {
                            ('*', true) | ('_', true) => Inline::Strong(children),
                            ('*' | '_', false) => Inline::Emphasis(children),
                            ('~', _) => Inline::Strike(children),
                            ('=', _) => Inline::Highlight(children),
                            _ => Inline::Text(inner),
                        });
                        index = end + width;
                        continue;
                    }
                }
            }
            text.extend(std::iter::repeat(character).take(run));
            index += run;
            continue;
        }

        text.push(character);
        index += 1;
    }
    flush!();
    tokens
}

fn find_unescaped(chars: &[char], start: usize, needle: char, width: usize) -> Option<usize> {
    if start >= chars.len() {
        return None;
    }
    let mut index = start;
    while index < chars.len() {
        if chars[index] == '\\' {
            index += 2;
            continue;
        }
        if chars[index] == needle {
            let run = 1 + chars[index..].iter().skip(1).take_while(|c| **c == needle).count();
            if run >= width {
                return Some(index);
            }
            index += run;
            continue;
        }
        index += 1;
    }
    None
}

fn find_sequence(chars: &[char], start: usize, needle: &str) -> Option<usize> {
    let needle: Vec<char> = needle.chars().collect();
    if start >= chars.len() {
        return None;
    }
    (start..chars.len()).find(|index| {
        index + needle.len() <= chars.len() && chars[*index..*index + needle.len()] == needle[..]
    })
}

fn find_matching_paren(chars: &[char], open: usize) -> Option<usize> {
    let mut depth = 0;
    let mut index = open;
    while index < chars.len() {
        match chars[index] {
            '(' => depth += 1,
            ')' => {
                depth -= 1;
                if depth == 0 {
                    return Some(index);
                }
            }
            '\\' => index += 1,
            _ => {}
        }
        index += 1;
    }
    None
}

fn find_closing_run(chars: &[char], start: usize, marker: char, width: usize) -> Option<usize> {
    let mut index = start;
    while index < chars.len() {
        if chars[index] == '\\' {
            index += 2;
            continue;
        }
        if chars[index] == marker {
            let run = 1 + chars[index..].iter().skip(1).take_while(|c| **c == marker).count();
            if run >= width {
                return Some(index);
            }
            index += run;
            continue;
        }
        index += 1;
    }
    None
}

pub fn plain_inline(tokens: &[Inline]) -> String {
    let mut output = String::new();
    for token in tokens {
        match token {
            Inline::Text(text) | Inline::Code(text) | Inline::Math(text) => output.push_str(text),
            Inline::Emphasis(children)
            | Inline::Strong(children)
            | Inline::Strike(children)
            | Inline::Highlight(children) => output.push_str(&plain_inline(children)),
            Inline::Link { text, .. } => output.push_str(&plain_inline(text)),
            Inline::Wiki { target, alias } => {
                output.push_str(alias.as_deref().unwrap_or(target));
            }
            Inline::Image { alt, .. } => output.push_str(alt),
            Inline::FootnoteRef(id) => output.push_str(id),
        }
    }
    output
}

pub fn inline_plain_text(source: &str) -> String {
    plain_inline(&parse_inline(source))
}

// ---------------------------------------------------------------------------
// Document helpers
// ---------------------------------------------------------------------------

pub fn extract_tags(source: &str) -> std::collections::BTreeSet<String> {
    let mut tags = std::collections::BTreeSet::new();
    let mut in_fence = false;
    let mut searchable = String::with_capacity(source.len());

    for line in source.lines() {
        let trimmed = line.trim_start();
        if trimmed.starts_with("```") || trimmed.starts_with("~~~") {
            in_fence = !in_fence;
            continue;
        }
        if in_fence {
            continue;
        }
        // Remove inline code, wiki links and link destinations before scanning.
        let mut cleaned = String::new();
        let chars: Vec<char> = line.chars().collect();
        let mut index = 0;
        while index < chars.len() {
            if chars[index] == '`' {
                if let Some(end) = find_unescaped(&chars, index + 1, '`', 1) {
                    index = end + 1;
                    continue;
                }
            }
            if chars[index] == '[' && index + 1 < chars.len() && chars[index + 1] == '[' {
                if let Some(end) = find_sequence(&chars, index + 2, "]]") {
                    index = end + 2;
                    continue;
                }
            }
            if chars[index] == ']' && index + 1 < chars.len() && chars[index + 1] == '(' {
                if let Some(end) = find_matching_paren(&chars, index + 1) {
                    index = end + 1;
                    continue;
                }
            }
            cleaned.push(chars[index]);
            index += 1;
        }
        searchable.push_str(&cleaned);
        searchable.push('\n');
    }

    let chars: Vec<char> = searchable.chars().collect();
    let mut index = 0;
    while index < chars.len() {
        if chars[index] != '#' {
            index += 1;
            continue;
        }
        let previous = if index == 0 { ' ' } else { chars[index - 1] };
        if previous.is_alphanumeric() || matches!(previous, '#' | '/' | '[' | '(' | '&') {
            index += 1;
            continue;
        }
        let start = index + 1;
        if start >= chars.len() || !chars[start].is_alphabetic() {
            index += 1;
            continue;
        }
        let mut end = start;
        while end < chars.len()
            && (chars[end].is_alphanumeric() || matches!(chars[end], '_' | '-' | '/'))
        {
            end += 1;
        }
        let mut tag: String = chars[start..end].iter().collect();
        while tag.ends_with('-') || tag.ends_with('/') {
            tag.pop();
        }
        let lower = tag.to_lowercase();
        let looks_hex = matches!(lower.len(), 3 | 6 | 8) && lower.chars().all(|c| c.is_ascii_hexdigit());
        if !tag.is_empty() && !looks_hex {
            tags.insert(lower);
        }
        index = end;
    }
    tags
}

pub fn title_candidate(source: &str) -> Option<String> {
    for block in parse(source) {
        let raw = match block {
            Block::Heading { level, text } if level <= 2 => text,
            Block::Paragraph(text) => text.lines().next().unwrap_or("").to_string(),
            _ => continue,
        };
        let plain = inline_plain_text(&raw);
        let trimmed = plain.trim();
        if trimmed.is_empty() {
            continue;
        }
        let mut title = trimmed
            .trim_start_matches(|c: char| c == '#' || c == '*' || c == '_' || c == '>')
            .trim()
            .to_string();
        if title.chars().count() > 80 {
            title = title.chars().take(80).collect();
            title.push('…');
        }
        if !title.is_empty() {
            return Some(title);
        }
    }
    None
}

pub fn plain_text(source: &str) -> String {
    let mut pieces = Vec::new();
    for block in parse(source) {
        match block {
            Block::Heading { text, .. } => pieces.push(inline_plain_text(&text)),
            Block::Paragraph(text) => pieces.push(inline_plain_text(&text)),
            Block::BulletList(items) | Block::OrderedList(items) => {
                for item in items {
                    pieces.push(inline_plain_text(&item.text));
                }
            }
            Block::Quote(text) => pieces.push(inline_plain_text(&text)),
            Block::Callout { title, text, .. } => {
                pieces.push(title);
                pieces.push(inline_plain_text(&text));
            }
            Block::Code { content, .. } => pieces.push(content),
            Block::Math(text) => pieces.push(text),
            Block::Table { headers, rows, .. } => {
                pieces.push(headers.join(" "));
                for row in rows {
                    pieces.push(row.join(" "));
                }
            }
            Block::Image { alt, .. } => pieces.push(alt),
            Block::Embed(name) => pieces.push(name),
            Block::Mermaid(text) => pieces.push(text),
            Block::Html(text) => pieces.push(text),
            Block::Footnote { id, text } => {
                pieces.push(format!("[^{id}] {}", inline_plain_text(&text)));
            }
            Block::Rule => {}
        }
    }
    pieces.join("\n")
}

/// Toggles the nth Markdown task checkbox, counting bullet and numbered tasks.
pub fn toggle_task(source: &str, task_index: usize) -> Option<String> {
    let normalized = source.replace("\r\n", "\n");
    let mut lines: Vec<String> = normalized.split('\n').map(|s| s.to_string()).collect();
    let mut seen = 0;
    let mut fence: Option<char> = None;
    let mut in_html = false;
    for line in &mut lines {
        let leading = line.trim_start();
        if let Some(marker) = fence {
            if leading.chars().take_while(|character| *character == marker).count() >= 3 {
                fence = None;
            }
            continue;
        }
        if leading.starts_with("```") || leading.starts_with("~~~") {
            fence = Some(if leading.starts_with('`') { '`' } else { '~' });
            continue;
        }
        // HTML blocks are painted as text, so task-like lines inside them are
        // not checkboxes and must not consume an index.
        if in_html {
            if leading.is_empty() {
                in_html = false;
            }
            continue;
        }
        if leading.starts_with('<')
            && !leading.starts_with("<http")
            && !leading.starts_with("<mailto")
        {
            in_html = true;
            continue;
        }
        let expanded = line.replace('\t', "    ");
        let indent = expanded.chars().take_while(|c| *c == ' ').count();
        if indent > 12 {
            continue;
        }
        let content = &expanded[indent..];
        let rest = if let Some(rest) = content
            .strip_prefix("- ")
            .or_else(|| content.strip_prefix("* "))
            .or_else(|| content.strip_prefix("+ "))
        {
            Some(rest)
        } else {
            let digits = content.chars().take_while(|c| c.is_ascii_digit()).count();
            if digits > 0 && digits <= 3 {
                content[digits..]
                    .strip_prefix(". ")
                    .or_else(|| content[digits..].strip_prefix(") "))
            } else {
                None
            }
        };
        let Some(rest) = rest else { continue };
        let trimmed = rest.trim_start();
        let updated = if trimmed.starts_with("[ ]") {
            Some(trimmed.replacen("[ ]", "[x]", 1))
        } else if trimmed.starts_with("[x]") || trimmed.starts_with("[X]") {
            Some(
                trimmed[..3].replacen("[x]", "[ ]", 1).replacen("[X]", "[ ]", 1)
                    + &trimmed[3..],
            )
        } else {
            None
        };
        if let Some(updated) = updated {
            if seen == task_index {
                let prefix_len = expanded.len() - rest.len();
                *line = format!("{}{}", &expanded[..prefix_len], updated);
                return Some(lines.join("\n"));
            }
            seen += 1;
        }
    }
    None
}

/// Splits YAML frontmatter from the Markdown body.
pub fn split_frontmatter(source: &str) -> (BTreeMap<String, String>, String) {
    let normalized = source.replace("\r\n", "\n");
    if !normalized.starts_with("---\n") {
        return (BTreeMap::new(), normalized);
    }
    let Some(end) = normalized[4..].find("\n---").map(|index| index + 4) else {
        return (BTreeMap::new(), normalized);
    };
    let header = &normalized[4..end];
    let body = normalized[end + 4..].trim_start_matches('\n').to_string();
    let mut map = BTreeMap::new();
    let mut pending_key: Option<String> = None;
    let mut pending_values: Vec<String> = Vec::new();
    let flush = |key: Option<String>, values: &mut Vec<String>, map: &mut BTreeMap<String, String>| {
        if let Some(key) = key {
            if !values.is_empty() {
                map.insert(key, values.join(", "));
                values.clear();
            }
        } else {
            values.clear();
        }
    };
    for line in header.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        if let Some(item) = trimmed.strip_prefix("- ") {
            if pending_key.is_some() {
                pending_values.push(item.trim().to_string());
            }
            continue;
        }
        if let Some((key, value)) = trimmed.split_once(':') {
            flush(pending_key.take(), &mut pending_values, &mut map);
            let key = key.trim().to_string();
            let value = value.trim();
            if value.is_empty() {
                pending_key = Some(key);
            } else {
                map.insert(key, value.trim_matches('"').trim_matches('\'').to_string());
            }
        }
    }
    flush(pending_key, &mut pending_values, &mut map);
    (map, body)
}

/// Renders a list of blocks back to canonical Markdown (used by the canvas
/// editor when a block changes type).
pub fn blocks_to_markdown(blocks: &[Block]) -> String {
    let mut pieces = Vec::new();
    for block in blocks {
        pieces.push(match block {
            Block::Heading { level, text } => format!("{} {}", "#".repeat(*level), text),
            Block::Paragraph(text) => text.clone(),
            Block::BulletList(items) => items
                .iter()
                .map(|item| {
                    let indent = "  ".repeat(item.level);
                    let task = match item.checked {
                        Some(true) => "[x] ",
                        Some(false) => "[ ] ",
                        None => "",
                    };
                    format!("{indent}- {task}{}", item.text)
                })
                .collect::<Vec<_>>()
                .join("\n"),
            Block::OrderedList(items) => items
                .iter()
                .enumerate()
                .map(|(index, item)| {
                    let indent = "  ".repeat(item.level);
                    format!("{indent}{}. {}", item.number.unwrap_or(index + 1), item.text)
                })
                .collect::<Vec<_>>()
                .join("\n"),
            Block::Quote(text) => text
                .lines()
                .map(|line| format!("> {line}"))
                .collect::<Vec<_>>()
                .join("\n"),
            Block::Callout { kind, title, text, collapsed } => {
                let mut output = format!("> [!{}] {}", kind.to_uppercase(), title);
                if *collapsed {
                    output.push_str("\n> -");
                } else {
                    for line in text.lines() {
                        output.push_str(&format!("\n> {line}"));
                    }
                }
                output
            }
            Block::Code { language, content } => {
                format!("```{}\n{content}\n```", language.clone().unwrap_or_default())
            }
            Block::Rule => "---".into(),
            Block::Math(text) => format!("$$\n{text}\n$$"),
            Block::Table { headers, rows, .. } => {
                let mut output = format!("| {} |", headers.join(" | "));
                output.push_str(&format!("\n| {} |", vec!["---"; headers.len()].join(" | ")));
                for row in rows {
                    output.push_str(&format!("\n| {} |", row.join(" | ")));
                }
                output
            }
            Block::Image { alt, source } => format!("![{alt}]({source})"),
            Block::Embed(name) => format!("![[{name}]]"),
            Block::Mermaid(text) => format!("```mermaid\n{text}\n```"),
            Block::Html(text) => text.clone(),
            Block::Footnote { id, text } => format!("[^{id}]: {text}"),
        });
    }
    pieces.join("\n\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn headings_keep_trailing_hashes_when_meaningful() {
        let blocks = parse("### C#");
        assert_eq!(blocks, vec![Block::Heading { level: 3, text: "C#".into() }]);
        let blocks = parse("## Done ##");
        assert_eq!(blocks, vec![Block::Heading { level: 2, text: "Done".into() }]);
    }

    #[test]
    fn a_blank_line_between_list_kinds_keeps_them_apart() {
        let blocks = parse("- bullet\n\n1. first\n2. second");
        assert!(matches!(blocks.first(), Some(Block::BulletList(_))));
        match blocks.get(1) {
            Some(Block::OrderedList(items)) => {
                assert_eq!(items.len(), 2);
                assert_eq!(items[0].number, Some(1));
            }
            other => panic!("expected an ordered list, got {other:?}"),
        }
    }

    #[test]
    fn tags_ignore_wiki_links_anchors_and_hex() {
        let tags = extract_tags("[[#Intro]] [x](#anchor) #real-tag C# #fff #fff123");
        assert!(tags.contains("real-tag"));
        assert!(!tags.contains("intro"));
        assert!(!tags.contains("anchor"));
        assert!(!tags.contains("fff"));
    }

    #[test]
    fn tasks_toggle_by_index() {
        let source = "- [ ] one\n1. [x] two\n- [ ] three";
        let updated = toggle_task(source, 0).unwrap();
        assert!(updated.starts_with("- [x] one"));
        let updated = toggle_task(source, 1).unwrap();
        assert!(updated.contains("1. [ ] two"));
        let updated = toggle_task(source, 2).unwrap();
        assert!(updated.ends_with("- [x] three"));
        assert!(toggle_task(source, 9).is_none());
    }

    #[test]
    fn inline_styles_parse() {
        let tokens = parse_inline("**bold** and *ital* and `code` and $x^2$");
        assert!(matches!(tokens[0], Inline::Strong(_)));
        assert!(matches!(tokens[2], Inline::Emphasis(_)));
        assert!(matches!(tokens[4], Inline::Code(_)));
        assert!(matches!(tokens[6], Inline::Math(_)));
    }

    #[test]
    fn wiki_and_markdown_links() {
        let tokens = parse_inline("[[Note|alias]][site](https://example.com)");
        assert!(matches!(tokens[0], Inline::Wiki { ref target, .. } if target == "Note"));
        assert!(matches!(tokens[1], Inline::Link { .. }));
    }

    #[test]
    fn tables_parse() {
        let blocks = parse("| A | B |\n| --- | ---: |\n| 1 | 2 |");
        match &blocks[0] {
            Block::Table { headers, alignments, rows, .. } => {
                assert_eq!(headers, &vec!["A".to_string(), "B".to_string()]);
                assert_eq!(alignments[1], Alignment::Right);
                assert_eq!(rows[0][1], "2");
            }
            other => panic!("unexpected {other:?}"),
        }
    }

    #[test]
    fn frontmatter_splits() {
        let (map, body) = split_frontmatter("---\ntitle: Hello\ntags: a, b\n---\n# Hi");
        assert_eq!(map.get("title").unwrap(), "Hello");
        assert_eq!(body.trim(), "# Hi");
    }

    #[test]
    fn task_toggling_skips_fenced_code_and_html() {
        let source = "```\n- [ ] example\n```\n<div>\n- [ ] markup\n</div>\n\n- [ ] real";
        let updated = toggle_task(source, 0).unwrap();
        assert!(updated.contains("- [ ] example"));
        assert!(updated.contains("- [ ] markup"));
        assert!(updated.contains("- [x] real"));
    }

    #[test]
    fn unclosed_comment_stays_literal() {
        assert!(removing_comments("%% alone").contains("%% alone"));
        assert_eq!(removing_comments("a %% hidden %% b"), "a  b");
    }

    #[test]
    fn non_ascii_text_parses_without_panicking() {
        assert_eq!(
            parse("Café ☕ au lait"),
            vec![Block::Paragraph("Café ☕ au lait".into())]
        );
        assert_eq!(parse("Café %% hidden %% lait").len(), 1);
        let long = "é".repeat(90);
        assert_eq!(title_candidate(&long).unwrap().chars().count(), 81);
    }

    #[test]
    fn inline_wiki_image_embeds_keep_their_target() {
        let tokens = parse_inline("before ![[photo.png]] after");
        assert!(tokens
            .iter()
            .any(|token| matches!(token, Inline::Image { source, .. } if source == "photo.png")));
        match &parse_inline("![[diagram.png|Architecture]]")[0] {
            Inline::Image { alt, source } => {
                assert_eq!(source, "diagram.png");
                assert_eq!(alt, "Architecture");
            }
            other => panic!("unexpected {other:?}"),
        }
    }

    #[test]
    fn footnotes_parse_definitions_and_references() {
        let blocks = parse("[^1]: A **useful** note\n  continued here\n\nBody[^1].");
        match &blocks[0] {
            Block::Footnote { id, text } => {
                assert_eq!(id, "1");
                assert!(text.contains("useful"));
                assert!(text.contains("continued"));
            }
            other => panic!("unexpected {other:?}"),
        }
        let inline = parse_inline("See[^1] and [^note].");
        assert!(inline.contains(&Inline::FootnoteRef("1".into())));
        assert!(inline.contains(&Inline::FootnoteRef("note".into())));
    }

    #[test]
    fn title_uses_first_heading() {
        assert_eq!(title_candidate("# A **bold** title").unwrap(), "A bold title");
        assert_eq!(title_candidate("Just a line\nsecond").unwrap(), "Just a line");
    }
}

