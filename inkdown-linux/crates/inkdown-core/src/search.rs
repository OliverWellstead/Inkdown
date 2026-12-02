//! Global search across every note and text box.

use crate::markdown;
use crate::models::CanvasDocument;
use uuid::Uuid;

#[derive(Clone, Debug, PartialEq)]
pub struct SearchHit {
    pub document_id: Uuid,
    pub title: String,
    pub snippet: String,
    /// `text`, `title` or `property`.
    pub field: String,
    pub paragraph_index: usize,
    pub score: i32,
}

/// Searches titles, prose, text boxes, properties, chart and graph titles.
pub fn search(documents: &[CanvasDocument], query: &str) -> Vec<SearchHit> {
    let needle = query.trim().to_lowercase();
    if needle.is_empty() {
        return Vec::new();
    }
    let mut hits = Vec::new();
    for document in documents {
        let title_lower = document.title.to_lowercase();
        if title_lower.contains(&needle) {
            hits.push(SearchHit {
                document_id: document.id,
                title: document.title.clone(),
                snippet: document.title.clone(),
                field: "title".into(),
                paragraph_index: 0,
                score: 100,
            });
        }
        for (index, item) in document.items.iter().enumerate() {
            if let Some(paragraph) = item.paragraph_data() {
                let text = markdown::plain_text(&paragraph.markdown);
                if let Some(snippet) = snippet_for(&text, &needle, 90) {
                    hits.push(SearchHit {
                        document_id: document.id,
                        title: document.title.clone(),
                        snippet,
                        field: "text".into(),
                        paragraph_index: index,
                        score: 50,
                    });
                }
            } else if let Some(text_box) = item.text_box_data() {
                if let Some(snippet) = snippet_for(&text_box.text, &needle, 90) {
                    hits.push(SearchHit {
                        document_id: document.id,
                        title: document.title.clone(),
                        snippet,
                        field: "text box".into(),
                        paragraph_index: index,
                        score: 45,
                    });
                }
            } else if let Some(chart) = item.chart_data() {
                if chart.title.to_lowercase().contains(&needle) {
                    hits.push(SearchHit {
                        document_id: document.id,
                        title: document.title.clone(),
                        snippet: chart.title.clone(),
                        field: "chart".into(),
                        paragraph_index: index,
                        score: 40,
                    });
                }
            } else if let Some(graph) = item.graph_data() {
                if graph.title.to_lowercase().contains(&needle) {
                    hits.push(SearchHit {
                        document_id: document.id,
                        title: document.title.clone(),
                        snippet: graph.title.clone(),
                        field: "graph".into(),
                        paragraph_index: index,
                        score: 40,
                    });
                }
            }
        }
        if let Some(frontmatter) = &document.frontmatter {
            for (key, value) in frontmatter {
                if key.to_lowercase().contains(&needle) || value.to_lowercase().contains(&needle) {
                    hits.push(SearchHit {
                        document_id: document.id,
                        title: document.title.clone(),
                        snippet: format!("{key}: {value}"),
                        field: "property".into(),
                        paragraph_index: 0,
                        score: 30,
                    });
                }
            }
        }
    }
    hits.sort_by(|a, b| b.score.cmp(&a.score).then_with(|| a.title.cmp(&b.title)));
    hits
}

pub fn snippet_for(text: &str, needle: &str, radius: usize) -> Option<String> {
    let needle: Vec<char> = needle.to_lowercase().chars().collect();
    if needle.is_empty() {
        return None;
    }
    // Lowercasing can change the length of a character (`İ` becomes two), so
    // map every lowercased char back to its index in the original text. Doing
    // byte arithmetic on `text` would panic or drift inside non-ASCII words.
    let characters: Vec<char> = text.chars().collect();
    let mut lowered: Vec<char> = Vec::with_capacity(characters.len());
    let mut origins: Vec<usize> = Vec::with_capacity(characters.len());
    for (index, character) in characters.iter().enumerate() {
        for lower in character.to_lowercase() {
            lowered.push(lower);
            origins.push(index);
        }
    }
    let position = lowered.windows(needle.len()).position(|window| window == needle)?;
    let match_start = origins[position];
    let match_end = origins
        .get(position + needle.len())
        .copied()
        .unwrap_or(characters.len());
    let start = match_start.saturating_sub(radius / 2);
    let end = (match_end + radius / 2).min(characters.len());
    let mut snippet = String::new();
    if start > 0 {
        snippet.push('…');
    }
    snippet.extend(&characters[start..end]);
    if end < characters.len() {
        snippet.push('…');
    }
    Some(snippet.replace('\n', " "))
}

#[derive(Clone, Debug, PartialEq)]
pub struct Backlink {
    pub document_id: Uuid,
    pub title: String,
    pub snippet: String,
    /// True for an explicit `[[wiki link]]`; false for a plain-text mention.
    pub linked: bool,
}

/// Finds notes that link to, or mention, the target note by title.
pub fn backlinks(documents: &[CanvasDocument], target_id: Uuid) -> Vec<Backlink> {
    let Some(target) = documents.iter().find(|document| document.id == target_id) else {
        return Vec::new();
    };
    let title = target.title.trim();
    if title.is_empty() {
        return Vec::new();
    }
    let needle = title.to_lowercase();
    let mut results = Vec::new();
    for document in documents {
        if document.id == target_id {
            continue;
        }
        let mut linked = false;
        let mut mention = None;
        for item in &document.items {
            let text = if let Some(paragraph) = item.paragraph_data() {
                paragraph.markdown.as_str()
            } else if let Some(text_box) = item.text_box_data() {
                text_box.text.as_str()
            } else {
                continue;
            };
            let has_link = crate::note_graph::wiki_links(text)
                .iter()
                .any(|target| target.eq_ignore_ascii_case(title));
            linked |= has_link;
            if has_link || mention.is_none() {
                let plain = markdown::plain_text(text);
                if let Some(snippet) = snippet_for(&plain, &needle, 110) {
                    mention = Some(snippet);
                } else if has_link && mention.is_none() {
                    // An aliased link (`[[Alpha|the summary]]`) never repeats the
                    // title in its plain text, so show the linking paragraph.
                    let collapsed = plain.split_whitespace().collect::<Vec<_>>().join(" ");
                    if !collapsed.is_empty() {
                        let mut snippet: String = collapsed.chars().take(110).collect();
                        if collapsed.chars().count() > 110 {
                            snippet.push('…');
                        }
                        mention = Some(snippet);
                    }
                }
            }
        }
        if let Some(snippet) = mention {
            results.push(Backlink {
                document_id: document.id,
                title: document.title.clone(),
                snippet,
                linked,
            });
        }
    }
    results.sort_by(|a, b| b.linked.cmp(&a.linked).then_with(|| a.title.cmp(&b.title)));
    results
}

/// Replaces every case-insensitive occurrence in prose and text boxes.
pub fn replace_all(document: &mut CanvasDocument, query: &str, replacement: &str) -> usize {
    let needle = query.trim().to_lowercase();
    if needle.is_empty() {
        return 0;
    }
    let mut count = 0;
    for item in &mut document.items {
        if let Some(paragraph) = item.paragraph_data_mut() {
            let (updated, replaced) = replace_case_insensitive(&paragraph.markdown, &needle, replacement);
            if replaced > 0 {
                paragraph.markdown = updated;
                count += replaced;
            }
        } else if let Some(text_box) = item.text_box_data_mut() {
            let (updated, replaced) = replace_case_insensitive(&text_box.text, &needle, replacement);
            if replaced > 0 {
                text_box.text = updated;
                count += replaced;
            }
        }
    }
    if count > 0 {
        document.updated_at = chrono::Utc::now();
    }
    if document.title.to_lowercase().contains(&needle) {
        let (updated, replaced) = replace_case_insensitive(&document.title, &needle, replacement);
        if replaced > 0 {
            document.title = updated;
            count += replaced;
            document.updated_at = chrono::Utc::now();
        }
    }
    count
}

fn replace_case_insensitive(source: &str, needle: &str, replacement: &str) -> (String, usize) {
    if source.is_ascii() && needle.is_ascii() {
        return replace_ascii_case_insensitive(source, needle, replacement);
    }
    // Lowercasing can change the byte length of some characters (`İ`, for
    // example), so the Unicode path matches whole chars and never slices at a
    // byte offset derived from a lowercased copy.
    replace_unicode_case_insensitive(source, needle, replacement)
}

fn replace_ascii_case_insensitive(source: &str, needle: &str, replacement: &str) -> (String, usize) {
    let lower = source.to_lowercase();
    let mut output = String::with_capacity(source.len());
    let mut cursor = 0;
    let mut count = 0;
    while let Some(found) = lower[cursor..].find(needle) {
        let start = cursor + found;
        output.push_str(&source[cursor..start]);
        output.push_str(replacement);
        cursor = start + needle.len();
        count += 1;
    }
    output.push_str(&source[cursor..]);
    (output, count)
}

fn replace_unicode_case_insensitive(source: &str, needle: &str, replacement: &str) -> (String, usize) {
    let chars: Vec<char> = source.chars().collect();
    let needle: Vec<char> = needle.chars().collect();
    if needle.is_empty() {
        return (source.to_string(), 0);
    }
    let mut output = String::with_capacity(source.len());
    let mut keep_from = 0usize;
    let mut index = 0usize;
    let mut count = 0usize;
    while index < chars.len() {
        let mut lowered = Vec::new();
        let mut end = index;
        while end < chars.len() && lowered.len() < needle.len() {
            lowered.extend(chars[end].to_lowercase());
            end += 1;
        }
        if lowered.starts_with(&needle) {
            output.extend(chars[keep_from..index].iter());
            output.push_str(replacement);
            keep_from = end;
            index = end;
            count += 1;
        } else {
            index += 1;
        }
    }
    output.extend(chars[keep_from..].iter());
    (output, count)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::{CanvasItem, ParagraphData};

    fn note(title: &str, text: &str) -> CanvasDocument {
        let mut document = CanvasDocument {
            title: title.into(),
            ..Default::default()
        };
        document.items.push(CanvasItem {
            id: crate::models::new_id(),
            x: 0.0,
            y: 0.0,
            width: 600.0,
            height: 40.0,
            kind: crate::models::ItemKind::paragraph(ParagraphData::new(text)),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        });
        document
    }

    #[test]
    fn finds_title_and_body() {
        let documents = vec![note("Alpha", "The quick brown fox"), note("Beta", "Nothing here")];
        let hits = search(&documents, "quick");
        assert_eq!(hits.len(), 1);
        assert!(hits[0].snippet.contains("quick"));
        assert_eq!(search(&documents, "alpha").len(), 1);
    }

    #[test]
    fn snippets_are_bounded() {
        let long = "word ".repeat(100) + "needle" + &" word".repeat(100);
        let snippet = snippet_for(&long, "needle", 40).unwrap();
        assert!(snippet.contains("needle"));
        assert!(snippet.chars().count() < 120);
    }

    #[test]
    fn snippets_keep_the_match_in_non_ascii_text() {
        let text = format!("{} needle tail", "café ☕ ".repeat(30));
        let snippet = snippet_for(&text, "needle", 40).unwrap();
        assert!(snippet.contains("needle"), "snippet lost the match: {snippet}");
        let partial = snippet_for("İstanbul needle", "needle", 20).unwrap();
        assert!(partial.contains("needle"));
    }

    #[test]
    fn replace_is_case_insensitive() {
        let mut document = note("Title", "Cat cat CAT");
        let replaced = replace_all(&mut document, "cat", "dog");
        assert_eq!(replaced, 3);
        assert_eq!(document.items[0].paragraph_data().unwrap().markdown, "dog dog dog");
    }

    #[test]
    fn replace_handles_unicode_without_losing_the_text() {
        let mut document = note("Café", "Café au lait");
        let replaced = replace_all(&mut document, "CAFÉ", "Tea");
        assert_eq!(replaced, 2);
        assert_eq!(document.title, "Tea");
        assert_eq!(document.items[0].paragraph_data().unwrap().markdown, "Tea au lait");

        // A lowercased `İ` expands to two chars; replacement must stay safe.
        let mut document = note("İstanbul", "İstanbul");
        let replaced = replace_all(&mut document, "istanbul", "x");
        assert_eq!(replaced, 0);
        assert_eq!(document.items[0].paragraph_data().unwrap().markdown, "İstanbul");
    }

    #[test]
    fn backlinks_distinguish_links_from_mentions() {
        let target = note("Alpha", "The target");
        let id = target.id;
        let linked = note("Linked", "See [[Alpha]] for the summary");
        let mention = note("Mention", "Alpha appears in this sentence");
        let unrelated = note("Other", "Nothing");
        let results = backlinks(&[target, linked, mention, unrelated], id);
        assert_eq!(results.len(), 2);
        assert_eq!(results[0].title, "Linked");
        assert!(results[0].linked);
        assert_eq!(results[1].title, "Mention");
        assert!(!results[1].linked);
    }

    #[test]
    fn backlinks_include_aliased_wiki_links() {
        let target = note("Alpha", "The target");
        let id = target.id;
        let aliased = note("Aliased", "See [[Alpha|the summary]] for details");
        let results = backlinks(&[target, aliased], id);
        assert_eq!(results.len(), 1);
        assert!(results[0].linked);
        assert!(results[0].snippet.contains("the summary"));
    }

    #[test]
    fn backlinks_ignore_the_note_itself_and_empty_titles() {
        let target = note("", "Self");
        let id = target.id;
        assert!(backlinks(&[target], id).is_empty());
    }
}
