// Ported from InkdownCore/MarkdownParser.swift and
// InkdownCore/MarkdownCompatibility.swift. The grammar deliberately matches the
// macOS renderer: Obsidian comments, wiki links, callouts, footnotes, display
// math, GFM tables, and fenced Mermaid/HTML blocks.

export type Alignment = "left" | "center" | "right" | "none";

export interface ListItem {
  text: string;
  checked?: boolean;
  level: number;
  ordered: boolean;
}

export type EmbedKind = "note" | "image" | "pdf" | "audio" | "video" | "file";

export interface MarkdownEmbed {
  target: string;
  displayTitle: string;
  kind: EmbedKind;
  width?: number;
}

export type Block =
  | { type: "frontmatter"; values: Record<string, string> }
  | { type: "heading"; level: number; text: string }
  | { type: "paragraph"; text: string }
  | { type: "bulletList"; items: ListItem[] }
  | { type: "orderedList"; items: ListItem[] }
  | { type: "quote"; text: string }
  | { type: "code"; language: string | null; content: string }
  | { type: "rule" }
  | { type: "math"; latex: string }
  | { type: "table"; headers: string[]; alignments: Alignment[]; rows: string[][] }
  | { type: "image"; alt: string; source: string }
  | { type: "html"; html: string }
  | { type: "mermaid"; source: string }
  | { type: "embed"; embed: MarkdownEmbed }
  | { type: "callout"; kind: string; title: string; text: string; collapsed?: boolean }
  | { type: "footnote"; id: string; text: string };

export interface ReferenceDefinition {
  destination: string;
  title?: string;
}

// MARK: - Comments

interface Marker {
  line: number;
  column: number;
}

export function removingComments(source: string): string {
  const lines = source.split("\n");
  const markers = commentMarkers(lines);
  if (!markers.size) return source;

  let output = "";
  let inFence = false;
  let fenceMarker = "";
  let inComment = false;

  for (let lineIndex = 0; lineIndex < lines.length; lineIndex += 1) {
    const line = lines[lineIndex];
    const trimmed = line.trim();
    if (!inFence && (trimmed.startsWith("```") || trimmed.startsWith("~~~"))) {
      inFence = true;
      fenceMarker = trimmed.slice(0, 3);
      output += `${line}\n`;
      continue;
    }
    if (inFence) {
      output += `${line}\n`;
      if (trimmed.startsWith(fenceMarker)) {
        inFence = false;
        fenceMarker = "";
      }
      continue;
    }

    let kept = "";
    let inCode = false;
    for (let column = 0; column < line.length; column += 1) {
      const character = line[column];
      if (character === "`") {
        inCode = !inCode;
        if (!inComment) kept += character;
        continue;
      }
      const key = `${lineIndex}:${column}`;
      if (!inCode && character === "%" && line[column + 1] === "%" && markers.has(key)) {
        inComment = !inComment;
        column += 1;
        continue;
      }
      if (!inComment) kept += character;
    }
    output += `${kept}\n`;
  }

  if (output.endsWith("\n")) output = output.slice(0, -1);
  return output;
}

function commentMarkers(lines: string[]): Set<string> {
  const found: Marker[] = [];
  let inFence = false;
  let fenceMarker = "";

  for (let lineIndex = 0; lineIndex < lines.length; lineIndex += 1) {
    const line = lines[lineIndex];
    const trimmed = line.trim();
    if (!inFence && (trimmed.startsWith("```") || trimmed.startsWith("~~~"))) {
      inFence = true;
      fenceMarker = trimmed.slice(0, 3);
      continue;
    }
    if (inFence) {
      if (trimmed.startsWith(fenceMarker)) {
        inFence = false;
        fenceMarker = "";
      }
      continue;
    }
    let inCode = false;
    for (let column = 0; column + 1 < line.length; column += 1) {
      if (line[column] === "`") {
        inCode = !inCode;
        continue;
      }
      if (!inCode && line[column] === "%" && line[column + 1] === "%") {
        found.push({ line: lineIndex, column });
        column += 1;
      }
    }
  }

  const complete = new Set<string>();
  for (let index = 0; index + 1 < found.length; index += 2) {
    complete.add(`${found[index].line}:${found[index].column}`);
    complete.add(`${found[index + 1].line}:${found[index + 1].column}`);
  }
  return complete;
}

// MARK: - Reference links

export function extractingReferenceDefinitions(source: string): {
  source: string;
  definitions: Record<string, ReferenceDefinition>;
} {
  const pattern = /^[ \t]{0,3}\[([^\]^][^\]]*)\]:[ \t]*(\S+)(?:[ \t]+["'(](.*?)["')])?[ \t]*$/;
  const definitions: Record<string, ReferenceDefinition> = {};
  const output: string[] = [];
  let inFence = false;
  let fenceMarker = "";

  for (const line of source.split("\n")) {
    const trimmed = line.trim();
    if (trimmed.startsWith("```") || trimmed.startsWith("~~~")) {
      const marker = trimmed.slice(0, 3);
      if (inFence && marker === fenceMarker) {
        inFence = false;
        fenceMarker = "";
      } else if (!inFence) {
        inFence = true;
        fenceMarker = marker;
      }
      output.push(line);
      continue;
    }
    if (!inFence) {
      const match = pattern.exec(line);
      if (match) {
        const label = match[1].trim().toLowerCase();
        const destination = match[2].replace(/^<|>$/g, "");
        definitions[label] = {
          destination,
          ...(match[3] !== undefined ? { title: match[3] } : {}),
        };
        continue;
      }
    }
    output.push(line);
  }
  return { source: output.join("\n"), definitions };
}

export function expandingReferenceLinks(
  source: string,
  definitions: Record<string, ReferenceDefinition>,
): string {
  if (!Object.keys(definitions).length) return source;
  const protectedCode = protectCode(source);
  let text = protectedCode.source;

  text = text.replace(/(?<!\\)(!?)\[([^\]]+)\]\[([^\]]*)\]/g, (match, bang: string, label: string, id: string) => {
    const key = (id || label).toLowerCase();
    const definition = definitions[`${key}`];
    if (!definition) return match;
    const title = definition.title ? ` "${definition.title}"` : "";
    return `${bang}[${label}](${definition.destination}${title})`;
  });

  text = text.replace(/(?<![!\\[])\[([^\]\n]+)\](?![(\[])/g, (match, label: string) => {
    const definition = definitions[`${label.toLowerCase()}`];
    if (!definition) return match;
    const title = definition.title ? ` "${definition.title}"` : "";
    return `[${label}](${definition.destination}${title})`;
  });

  return restoreCode(text, protectedCode.values);
}

function protectCode(source: string): { source: string; values: string[] } {
  const values: string[] = [];
  let output = "";
  let index = 0;

  while (index < source.length) {
    // Fenced blocks first.
    const fence = /^(```|~~~)/.exec(source.slice(index));
    if (fence && (index === 0 || source[index - 1] === "\n")) {
      const marker = fence[1];
      const start = index;
      let cursor = source.indexOf("\n", index);
      if (cursor === -1) cursor = source.length;
      let end = source.length;
      while (cursor < source.length) {
        const lineStart = cursor + 1;
        const lineEnd = source.indexOf("\n", lineStart);
        const line = source.slice(lineStart, lineEnd === -1 ? source.length : lineEnd);
        if (line.trim().startsWith(marker)) {
          end = lineEnd === -1 ? source.length : lineEnd;
          break;
        }
        cursor = lineEnd === -1 ? source.length : lineEnd;
      }
      values.push(source.slice(start, end));
      output += `\uE000code${values.length - 1}\uE001`;
      index = end;
      continue;
    }
    if (source[index] === "`") {
      const run = /^`+/.exec(source.slice(index));
      const marker = run ? run[0] : "`";
      const close = source.indexOf(marker, index + marker.length);
      if (close !== -1) {
        values.push(source.slice(index, close + marker.length));
        output += `\uE000code${values.length - 1}\uE001`;
        index = close + marker.length;
        continue;
      }
    }
    output += source[index];
    index += 1;
  }
  return { source: output, values };
}

function restoreCode(source: string, values: string[]): string {
  return source.replace(/\uE000code(\d+)\uE001/g, (match, raw: string) => {
    const index = Number(raw);
    return values[index] ?? match;
  });
}

// MARK: - Block parser

export function parseMarkdown(source: string): Block[] {
  const normalized = removingComments(source)
    .replace(/\r\n/g, "\n")
    .replace(/\r/g, "\n");
  const extraction = extractingReferenceDefinitions(normalized);
  const definitions = extraction.definitions;
  const lines = extraction.source.split("\n");
  const blocks: Block[] = [];
  let index = 0;

  // YAML frontmatter is metadata only at the very top of the file.
  const firstContent = lines.findIndex((line) => line.trim().length > 0);
  if (firstContent >= 0 && lines[firstContent].trim() === "---") {
    let cursor = firstContent + 1;
    const properties: Record<string, string> = {};
    let pendingKey: string | null = null;
    let pendingValues: string[] = [];
    while (cursor < lines.length) {
      const line = lines[cursor];
      const trimmed = line.trim();
      if (trimmed === "---") {
        if (pendingKey && pendingValues.length) {
          properties[pendingKey] = pendingValues.join(", ");
        }
        index = cursor + 1;
        blocks.push({ type: "frontmatter", values: properties });
        break;
      }
      if (!trimmed) {
        cursor += 1;
        continue;
      }
      if (trimmed === "-" || trimmed.startsWith("- ")) {
        const value = trimmed.slice(trimmed === "-" ? 1 : 2).trim();
        if (pendingKey && value) pendingValues.push(value);
        cursor += 1;
        continue;
      }
      const separator = trimmed.indexOf(":");
      if (separator > 0) {
        const key = trimmed.slice(0, separator).trim();
        let value = trimmed.slice(separator + 1).trim();
        if (pendingKey && pendingValues.length) {
          properties[pendingKey] = pendingValues.join(", ");
        }
        pendingValues = [];
        pendingKey = key;
        if (value.startsWith("[") && value.endsWith("]")) {
          value = value
            .slice(1, -1)
            .split(",")
            .map((entry) => entry.trim())
            .join(", ");
          properties[key] = value;
        } else if (!value) {
          // The next indented list fills this key.
        } else {
          properties[key] = value.replace(/^["']|["']$/g, "");
          pendingKey = null;
          pendingValues = [];
        }
        cursor += 1;
        continue;
      }
      if (pendingKey && pendingValues.length) {
        properties[pendingKey] = pendingValues.join(", ");
        pendingValues = [];
      }
      cursor += 1;
    }
  }

  while (index < lines.length) {
    const line = lines[index];
    const trimmed = line.trim();

    if (!trimmed) {
      index += 1;
      continue;
    }

    // Fenced code, Mermaid, and HTML.
    if (trimmed.startsWith("```") || trimmed.startsWith("~~~")) {
      const fenceCharacter = trimmed[0];
      let fenceLength = 0;
      while (trimmed[fenceLength] === fenceCharacter) fenceLength += 1;
      const fence = fenceCharacter.repeat(fenceLength);
      const info = trimmed.slice(fenceLength).trim();
      const language = info.split(/\s+/)[0] || null;
      const codeLines: string[] = [];
      index += 1;
      while (index < lines.length) {
        const rawCandidate = lines[index];
        const candidate = rawCandidate.trim();
        const closingLength = candidate.length - candidate.replace(new RegExp(`^\\${fenceCharacter}+`), "").length;
        if (
          candidate.startsWith(fence) &&
          closingLength >= fenceLength &&
          candidate.slice(closingLength).trim() === ""
        ) {
          index += 1;
          break;
        }
        codeLines.push(rawCandidate);
        index += 1;
      }
      const content = codeLines.join("\n");
      if (language?.toLowerCase() === "mermaid") {
        blocks.push({ type: "mermaid", source: content });
      } else {
        blocks.push({ type: "code", language: language || null, content });
      }
      continue;
    }

    if (trimmed.startsWith("<!--")) {
      const htmlLines = [trimmed];
      index += 1;
      while (index < lines.length) {
        htmlLines.push(lines[index]);
        if (lines[index].includes("-->")) {
          index += 1;
          break;
        }
        index += 1;
      }
      blocks.push({ type: "html", html: htmlLines.join("\n") });
      continue;
    }

    const blockTag = blockHTMLTag(trimmed);
    if (blockTag) {
      const voidTags = new Set(["hr", "br", "img", "input", "meta", "link"]);
      const selfContained =
        trimmed.includes("/>") || trimmed.toLowerCase().includes(`</${blockTag}>`);
      const htmlLines = [trimmed];
      index += 1;
      if (!voidTags.has(blockTag) && !selfContained) {
        while (index < lines.length) {
          htmlLines.push(lines[index]);
          const done = lines[index].toLowerCase().includes(`</${blockTag}>`);
          index += 1;
          if (done) break;
        }
      }
      blocks.push({ type: "html", html: htmlLines.join("\n") });
      continue;
    }

    // Display math: $$ … $$ or \[ … \]
    if (trimmed === "$$" || trimmed.startsWith("$$")) {
      if (trimmed.length > 4 && trimmed.endsWith("$$")) {
        blocks.push({ type: "math", latex: trimmed.slice(2, -2).trim() });
        index += 1;
        continue;
      }
      const mathLines: string[] = [];
      index += 1;
      while (index < lines.length) {
        if (lines[index].trim() === "$$") {
          index += 1;
          break;
        }
        mathLines.push(lines[index]);
        index += 1;
      }
      blocks.push({ type: "math", latex: mathLines.join("\n") });
      continue;
    }

    if (trimmed === "\\[" || trimmed.startsWith("\\[")) {
      const first = trimmed.slice(2);
      const inlineClose = first.indexOf("\\]");
      if (inlineClose !== -1) {
        blocks.push({ type: "math", latex: first.slice(0, inlineClose).trim() });
        index += 1;
        continue;
      }
      const mathLines: string[] = first ? [first] : [];
      index += 1;
      while (index < lines.length) {
        const close = lines[index].indexOf("\\]");
        if (close !== -1) {
          mathLines.push(lines[index].slice(0, close));
          index += 1;
          break;
        }
        mathLines.push(lines[index]);
        index += 1;
      }
      blocks.push({ type: "math", latex: mathLines.join("\n") });
      continue;
    }

    const heading = parseHeading(trimmed);
    if (heading) {
      blocks.push(heading);
      index += 1;
      continue;
    }

    if (isRule(trimmed)) {
      blocks.push({ type: "rule" });
      index += 1;
      continue;
    }

    if (trimmed.includes("|") && index + 1 < lines.length && isTableDelimiter(lines[index + 1])) {
      const headers = parseTableRow(trimmed);
      const alignments = parseTableAlignments(lines[index + 1]);
      const rows: string[][] = [];
      index += 2;
      while (index < lines.length) {
        const candidate = lines[index].trim();
        if (!candidate || !candidate.includes("|")) break;
        let cells = parseTableRow(candidate);
        if (cells.length < headers.length) {
          cells = [...cells, ...Array(headers.length - cells.length).fill("")];
        } else if (cells.length > headers.length) {
          cells = cells.slice(0, headers.length);
        }
        rows.push(cells);
        index += 1;
      }
      blocks.push({ type: "table", headers, alignments, rows });
      continue;
    }

    const footnote = parseFootnote(trimmed);
    if (footnote) {
      const footnoteLines = [footnote.text];
      index += 1;
      while (index < lines.length) {
        const candidate = lines[index];
        if (candidate.startsWith("  ") || candidate.startsWith("\t")) {
          footnoteLines.push(candidate.trim());
          index += 1;
        } else {
          break;
        }
      }
      blocks.push({
        type: "footnote",
        id: footnote.id,
        text: footnoteLines.filter(Boolean).join("\n"),
      });
      continue;
    }

    const callout = parseCalloutHeader(trimmed);
    if (callout) {
      const quoteLines: string[] = [];
      index += 1;
      while (index < lines.length) {
        const candidate = lines[index].trim();
        if (!candidate.startsWith(">")) break;
        let content = candidate.slice(1);
        if (content.startsWith(" ")) content = content.slice(1);
        quoteLines.push(content);
        index += 1;
      }
      blocks.push({
        type: "callout",
        kind: callout.kind,
        title: callout.title,
        text: quoteLines.join("\n"),
        ...(callout.collapsed !== undefined ? { collapsed: callout.collapsed } : {}),
      });
      continue;
    }

    if (trimmed.startsWith(">")) {
      const quoteLines: string[] = [];
      while (index < lines.length) {
        const candidate = lines[index].trim();
        if (!candidate.startsWith(">")) break;
        let content = candidate.slice(1);
        if (content.startsWith(" ")) content = content.slice(1);
        quoteLines.push(content);
        index += 1;
      }
      blocks.push({ type: "quote", text: quoteLines.join("\n") });
      continue;
    }

    const firstItem = parseListLine(line);
    if (firstItem) {
      const ordered = firstItem.ordered;
      const items: ListItem[] = [firstItem.item];
      index += 1;
      while (index < lines.length) {
        const candidateRaw = lines[index];
        const candidate = candidateRaw.trim();
        if (!candidate) break;
        const next = parseListLine(candidateRaw);
        if (next && (next.ordered === ordered || next.indent > 0)) {
          items.push({ ...next.item, ordered: next.ordered });
          index += 1;
          continue;
        }
        if (candidateRaw.startsWith("  ") && !candidate.startsWith("```")) {
          const continuation = candidate.trim();
          if (continuation) {
            const last = items.pop() as ListItem;
            items.push({ ...last, text: `${last.text}\n${continuation}` });
          }
          index += 1;
          continue;
        }
        break;
      }
      blocks.push({ type: ordered ? "orderedList" : "bulletList", items });
      continue;
    }

    if (trimmed.startsWith("![")) {
      const image = parseImage(trimmed);
      if (image) {
        blocks.push({ type: "image", alt: image.alt, source: image.source });
        index += 1;
        continue;
      }
    }

    if (trimmed.startsWith("![[") && trimmed.endsWith("]]")) {
      const embed = parseEmbed(trimmed.slice(3, -2));
      if (embed) {
        blocks.push({ type: "embed", embed });
        index += 1;
        continue;
      }
    }

    // Paragraph: gather until a blank line or the start of another block.
    const paragraphLines: string[] = [];
    while (index < lines.length) {
      const candidateRaw = lines[index];
      const candidate = candidateRaw.trim();
      if (!candidate) break;
      if (paragraphLines.length && startsBlock(candidate, lines, index)) break;
      paragraphLines.push(candidateRaw.trim());
      index += 1;
    }
    const paragraph = paragraphLines.join("\n");
    if (paragraph) blocks.push({ type: "paragraph", text: paragraph });
  }

  return blocks.map((block) => expandReferences(block, definitions));
}

function expandReferences(block: Block, definitions: Record<string, ReferenceDefinition>): Block {
  if (!Object.keys(definitions).length) return block;
  const expand = (text: string) => expandingReferenceLinks(text, definitions);
  switch (block.type) {
    case "heading":
      return { ...block, text: expand(block.text) };
    case "paragraph":
      return { type: "paragraph", text: removingBlockIdentifiers(expand(block.text)) };
    case "quote":
      return { ...block, text: expand(block.text) };
    case "bulletList":
    case "orderedList":
      return { ...block, items: block.items.map((item) => ({ ...item, text: expand(item.text) })) };
    case "table":
      return {
        ...block,
        headers: block.headers.map(expand),
        rows: block.rows.map((row) => row.map(expand)),
      };
    case "callout":
      return { ...block, title: expand(block.title), text: expand(block.text) };
    case "footnote":
      return { ...block, text: expand(block.text) };
    default:
      return block;
  }
}

export function removingBlockIdentifiers(source: string): string {
  return source.replace(/[ \t]+\^[A-Za-z0-9-]+[ \t]*$/gm, "");
}

// MARK: - Block helpers

function parseHeading(line: string): Block | null {
  let level = 0;
  while (line[level] === "#") level += 1;
  if (level < 1 || level > 6) return null;
  const remainder = line.slice(level);
  if (!/^\s/.test(remainder)) return null;
  return { type: "heading", level, text: cleanedHeadingText(remainder) };
}

export function cleanedHeadingText(raw: string): string {
  return raw.replace(/\s+#+\s*$/, "").trim();
}

function isRule(line: string): boolean {
  const compact = line.replace(/\s/g, "");
  if (compact.length < 3) return false;
  const first = compact[0];
  if (!"-_*".includes(first)) return false;
  return [...compact].every((character) => character === first);
}

function startsBlock(line: string, lines: string[], index: number): boolean {
  if (line.startsWith("```") || line.startsWith("~~~")) return true;
  if (line === "$$" || line.startsWith("\\[")) return true;
  if (parseHeading(line)) return true;
  if (isRule(line)) return true;
  if (line.startsWith(">")) return true;
  if (line.startsWith("[^") && line.includes("]:")) return true;
  if (parseListLine(line)) return true;
  if (line.includes("|") && index + 1 < lines.length && isTableDelimiter(lines[index + 1])) return true;
  if (line.startsWith("![") || line.startsWith("![[")) return true;
  if (line.startsWith("[[") && line.endsWith("]]")) return true;
  if (line.startsWith("<!--") || blockHTMLTag(line)) return true;
  return false;
}

interface ParsedListLine {
  item: ListItem;
  ordered: boolean;
  indent: number;
}

function parseListLine(raw: string): ParsedListLine | null {
  const leading = /^[ \t]*/.exec(raw)?.[0] ?? "";
  let width = 0;
  for (const character of leading) width += character === "\t" ? 4 : 1;
  const level = Math.max(0, Math.floor(width / 2));
  const line = raw.trim();

  if (line && "-*+".includes(line[0])) {
    const remainder = line.slice(1);
    if (/^\s/.test(remainder)) {
      let text = remainder.trim();
      let checked: boolean | undefined;
      const match = /^\[([ xX])\](?:\s|$)/.exec(text);
      if (match) {
        checked = match[1].toLowerCase() === "x";
        text = text.slice(match[0].length).trim();
      }
      return { item: { text, checked, level, ordered: false }, ordered: false, indent: width };
    }
  }

  const orderedMatch = /^(\d+)[.)]\s+/.exec(line);
  if (orderedMatch) {
    let text = line.slice(orderedMatch[0].length).trim();
    let checked: boolean | undefined;
    const match = /^\[([ xX])\](?:\s|$)/.exec(text);
    if (match) {
      checked = match[1].toLowerCase() === "x";
      text = text.slice(match[0].length).trim();
    }
    return { item: { text, checked, level, ordered: true }, ordered: true, indent: width };
  }

  return null;
}

function parseCalloutHeader(line: string): { kind: string; title: string; collapsed?: boolean } | null {
  if (!line.startsWith(">") || !line.includes("[!")) return null;
  let content = line.slice(1).trim();
  if (!content.startsWith("[!")) return null;
  const close = content.indexOf("]");
  if (close < 0) return null;
  const kind = content.slice(2, close).toLowerCase();
  if (!kind) return null;
  let remainder = content.slice(close + 1);
  let collapsed: boolean | undefined;
  if (remainder.startsWith("+") || remainder.startsWith("-")) {
    collapsed = remainder[0] === "-";
    remainder = remainder.slice(1);
  }
  return { kind, title: remainder.trim(), ...(collapsed !== undefined ? { collapsed } : {}) };
}

function blockHTMLTag(line: string): string | null {
  if (!line.startsWith("<")) return null;
  const rest = line.slice(1);
  if (!/^[A-Za-z]/.test(rest)) return null;
  const name = /^[A-Za-z0-9]+/.exec(rest)?.[0].toLowerCase();
  if (!name) return null;
  const blockTags = new Set([
    "address", "article", "aside", "blockquote", "details", "dialog",
    "div", "dl", "fieldset", "figcaption", "figure", "footer", "form",
    "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "iframe",
    "main", "nav", "ol", "p", "pre", "section", "summary", "table",
    "ul", "video", "audio", "canvas", "svg",
  ]);
  return blockTags.has(name) ? name : null;
}

function parseFootnote(line: string): { id: string; text: string } | null {
  const match = /^\[\^([^\]]+)\]:\s*(.*)$/.exec(line);
  return match ? { id: match[1], text: match[2] } : null;
}

export function isTableDelimiter(raw: string): boolean {
  const trimmed = raw.trim();
  if (!trimmed.includes("-")) return false;
  const cells = parseTableRow(trimmed);
  if (!cells.length) return false;
  return cells.every((cell) => {
    let content = cell.trim();
    if (content.startsWith(":")) content = content.slice(1);
    if (content.endsWith(":")) content = content.slice(0, -1);
    return content.length > 0 && /^-+$/.test(content);
  });
}

export function parseTableRow(raw: string): string[] {
  let trimmed = raw.trim();
  if (trimmed.startsWith("|")) trimmed = trimmed.slice(1);
  if (trimmed.endsWith("|")) trimmed = trimmed.slice(0, -1);
  const cells: string[] = [];
  let current = "";
  let escaped = false;
  for (const character of trimmed) {
    if (escaped) {
      if (character === "|") current += "|";
      else current += `\\${character}`;
      escaped = false;
    } else if (character === "\\") {
      escaped = true;
    } else if (character === "|") {
      cells.push(current.trim());
      current = "";
    } else {
      current += character;
    }
  }
  cells.push(current.trim());
  return cells;
}

function parseTableAlignments(raw: string): Alignment[] {
  return parseTableRow(raw).map((cell) => {
    const trimmed = cell.trim();
    const left = trimmed.startsWith(":");
    const right = trimmed.endsWith(":");
    if (left && right) return "center";
    if (right) return "right";
    if (left) return "left";
    return "none";
  });
}

function parseImage(line: string): { alt: string; source: string } | null {
  if (!line.startsWith("![")) return null;
  const close = line.indexOf("]");
  if (close < 0) return null;
  const alt = line.slice(2, close);
  if (line[close + 1] !== "(") return null;
  const closeParen = line.lastIndexOf(")");
  if (closeParen <= close + 2) return null;
  return { alt, source: line.slice(close + 2, closeParen) };
}

export function parseEmbed(raw: string): MarkdownEmbed | null {
  const parts = raw.split("|");
  const target = parts[0].trim();
  if (!target) return null;
  const width = parts[1] && /^\d+$/.test(parts[1].trim()) ? Number(parts[1].trim()) : undefined;
  const path = target.split("#")[0];
  const extension = path.includes(".") ? path.split(".").pop()?.toLowerCase() ?? "" : "";
  const kind: EmbedKind =
    ["png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "bmp", "heic"].includes(extension)
      ? "image"
      : extension === "pdf"
        ? "pdf"
        : ["mp3", "wav", "m4a", "ogg", "flac", "aac"].includes(extension)
          ? "audio"
          : ["mp4", "mov", "webm", "m4v"].includes(extension)
            ? "video"
            : extension
              ? "file"
              : "note";
  const fileName = path.split("/").pop() ?? path;
  const displayTitle = kind === "note" ? path : fileName;
  return { target, displayTitle, kind, ...(width ? { width } : {}) };
}

// MARK: - Tags, links, headings

export function extractTags(source: string): Set<string> {
  const tags = new Set<string>();
  let searchable = source;
  for (const pattern of [
    /```[\s\S]*?```/g,
    /~~~[\s\S]*?~~~/g,
    /\$\$[\s\S]*?\$\$/g,
    /`[^`\n]*`/g,
    /!?\[\[[^\]]*\]\]/g,
    /!?\[[^\]\n]*\]\([^)\n]*\)/g,
  ]) {
    searchable = searchable.replace(pattern, " ");
  }
  const pattern = /(^|[^\w#!/#])#([A-Za-z][A-Za-z0-9_/-]*)/g;
  for (const match of searchable.matchAll(pattern)) {
    const tag = match[2].toLowerCase();
    if (tag !== "fff" && tag !== "000") tags.add(tag);
  }
  return tags;
}

export function wikiLinks(source: string): string[] {
  const links: string[] = [];
  const pattern = /(?<!!)\[\[([^\]|]+)(?:\|[^\]]+)?\]\]/g;
  for (const match of source.matchAll(pattern)) {
    const name = match[1].trim();
    if (name) links.push(name);
  }
  return links;
}

export function linkDestinations(source: string): string[] {
  const links = wikiLinks(source);
  for (const match of source.matchAll(/\[[^\]]+\]\(([^)]+)\)/g)) {
    links.push(match[1]);
  }
  return links;
}

export function togglingTask(source: string, taskIndex: number): string | null {
  const lines = source.replace(/\r\n/g, "\n").split("\n");
  const pattern = /^(\s*(?:[-*+]|\d+[.)])\s+)\[( |x|X)\]/;
  let seen = 0;
  let inFence = false;
  let fenceMarker = "";
  let firstContent = true;
  let inFrontmatter = false;
  let inCallout = false;

  for (let index = 0; index < lines.length; index += 1) {
    const raw = lines[index];
    const trimmed = raw.trim();

    if (firstContent && trimmed === "---") {
      inFrontmatter = true;
      firstContent = false;
      continue;
    }
    firstContent = false;
    if (inFrontmatter) {
      if (trimmed === "---") inFrontmatter = false;
      continue;
    }

    // The renderer shows fenced code verbatim, so its `- [ ]` lines are not
    // checkboxes and must not consume a task index.
    if (trimmed.startsWith("```") || trimmed.startsWith("~~~")) {
      const marker = trimmed.slice(0, 3);
      if (inFence && marker === fenceMarker) {
        inFence = false;
        fenceMarker = "";
      } else if (!inFence) {
        inFence = true;
        fenceMarker = marker;
      }
      continue;
    }
    if (inFence) continue;

    let candidate = raw;
    if (/^\s*>/.test(raw)) {
      // Callout bodies are rendered as nested Markdown (so their tasks get
      // checkboxes); a plain blockquote is rendered inline and does not.
      if (/^\s*>\s*\[!/.test(raw)) inCallout = true;
      if (!inCallout) continue;
      candidate = raw;
      while (/^\s*>/.test(candidate)) candidate = candidate.replace(/^\s*>\s?/, "");
    } else {
      inCallout = false;
    }

    const match = pattern.exec(candidate);
    if (!match) continue;
    if (seen === taskIndex) {
      const checked = match[2].toLowerCase() === "x";
      const prefix = raw.slice(0, raw.length - candidate.length);
      lines[index] = `${prefix}${match[1]}[${checked ? " " : "x"}]${candidate.slice(match[0].length)}`;
      return lines.join("\n");
    }
    seen += 1;
  }
  return null;
}

export interface MarkdownHeading {
  id: string;
  level: number;
  title: string;
}

export function headings(source: string): MarkdownHeading[] {
  const result: MarkdownHeading[] = [];
  const seen = new Map<string, number>();
  let inFence = false;
  let fenceMarker = "";
  let inFrontmatter = false;
  let frontmatterDone = false;
  const lines = source.split("\n");
  let firstContent = true;

  for (const line of lines) {
    const trimmed = line.trim();
    if (firstContent && trimmed === "---") {
      inFrontmatter = true;
      firstContent = false;
      continue;
    }
    firstContent = false;
    if (inFrontmatter) {
      if (trimmed === "---") {
        inFrontmatter = false;
        frontmatterDone = true;
      }
      continue;
    }
    if (trimmed.startsWith("```") || trimmed.startsWith("~~~")) {
      const marker = trimmed.slice(0, 3);
      if (inFence && marker === fenceMarker) {
        inFence = false;
        fenceMarker = "";
      } else if (!inFence) {
        inFence = true;
        fenceMarker = marker;
      }
      continue;
    }
    if (inFence) continue;
    const heading = parseHeading(trimmed);
    if (!heading || heading.type !== "heading") continue;
    const title = plainInline(heading.text);
    if (!title) continue;
    const base = slug(title);
    const count = seen.get(base) ?? 0;
    seen.set(base, count + 1);
    result.push({ id: count === 0 ? base : `${base}-${count}`, level: heading.level, title });
  }
  void frontmatterDone;
  return result;
}

export function slug(text: string): string {
  return text
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "") || "section";
}

// MARK: - Plain text

export function plainText(source: string): string {
  const pieces: string[] = [];
  for (const block of parseMarkdown(source)) {
    switch (block.type) {
      case "heading":
      case "paragraph":
      case "quote":
        pieces.push(plainInline(block.text));
        break;
      case "bulletList":
      case "orderedList":
        pieces.push(...block.items.map((item) => plainInline(item.text)));
        break;
      case "code":
        pieces.push(block.content);
        break;
      case "table":
        pieces.push(block.headers.join(" "));
        for (const row of block.rows) pieces.push(row.join(" "));
        break;
      case "image":
        pieces.push(block.alt);
        break;
      case "html":
        pieces.push(plainInline(stripHTML(block.html)));
        break;
      case "mermaid":
        pieces.push(block.source);
        break;
      case "embed":
        pieces.push(block.embed.displayTitle);
        break;
      case "callout":
        pieces.push(block.title, plainInline(block.text));
        break;
      case "footnote":
        pieces.push(plainInline(block.text));
        break;
      case "frontmatter":
        pieces.push(...Object.values(block.values));
        break;
      case "math":
      case "rule":
        break;
    }
  }
  return pieces.join("\n");
}

export function titleCandidate(source: string): string | null {
  for (const block of parseMarkdown(source)) {
    let raw: string | null = null;
    switch (block.type) {
      case "heading":
      case "paragraph":
      case "quote":
        raw = block.text;
        break;
      case "bulletList":
      case "orderedList":
        raw = block.items[0]?.text ?? null;
        break;
      case "table":
        raw = block.headers[0] ?? null;
        break;
      default:
        raw = null;
    }
    if (!raw) continue;
    let value = plainInline(raw).replace(/\n/g, " ").replace(/\s+/g, " ").trim();
    if (!value) continue;
    if (value.length > 64) value = value.slice(0, 64).trim();
    return value;
  }
  return null;
}

/**
 * Strips inline Markdown for titles, previews, search, and export. Code spans,
 * math, and backslash escapes are protected before markers are removed, so
 * `$x^2$` stays `x^2` and `\*literal\*` stays literal.
 */
export function plainInline(source: string): string {
  let text = removingComments(source);

  text = text.replace(
    /!?\[\[([^\]|#]+)(?:#([^\]|]+))?(?:\|([^\]]+))?\]\]/g,
    (_match, target: string, fragment: string | undefined, alias: string | undefined) => {
      if (alias?.trim()) return alias;
      if (fragment && !fragment.startsWith("^")) return `${target} › ${fragment}`;
      return target;
    },
  );

  const protectedValues: string[] = [];
  const token = (value: string): string => {
    protectedValues.push(value);
    return `\uE000${protectedValues.length - 1}\uE001`;
  };

  let masked = "";
  let index = 0;
  while (index < text.length) {
    const character = text[index];
    if (character === "`") {
      const run = /^`+/.exec(text.slice(index));
      const marker = run ? run[0] : "`";
      const close = text.indexOf(marker, index + marker.length);
      if (close !== -1) {
        masked += token(text.slice(index + marker.length, close));
        index = close + marker.length;
        continue;
      }
    }
    if (character === "$") {
      const display = text.startsWith("$$", index);
      const delimiter = display ? "$$" : "$";
      const start = index + delimiter.length;
      const close = text.indexOf(delimiter, start);
      if (close !== -1) {
        masked += token(text.slice(start, close));
        index = close + delimiter.length;
        continue;
      }
    }
    if (character === "\\" && index + 1 < text.length) {
      masked += token(text[index + 1]);
      index += 2;
      continue;
    }
    masked += character;
    index += 1;
  }
  text = masked;

  text = text.replace(/!\[([^\]]*)\]\([^)]*\)/g, "$1");
  text = text.replace(/\[([^\]]+)\]\([^)]*\)/g, "$1");
  text = text.replace(/<[^>]+>/g, "");
  text = text.replace(/[`*_~^=]/g, "");

  text = text.replace(/\uE000(\d+)\uE001/g, (match, raw: string) => {
    const value = protectedValues[Number(raw)];
    return value ?? match;
  });

  return decodeEntities(text);
}

export function stripHTML(html: string): string {
  return html
    .replace(/<script[\s\S]*?<\/script>/gi, " ")
    .replace(/<style[\s\S]*?<\/style>/gi, " ")
    .replace(/<[^>]+>/g, " ");
}

// MARK: - Entities

const ENTITIES: Record<string, string> = {
  amp: "&",
  lt: "<",
  gt: ">",
  quot: '"',
  apos: "'",
  nbsp: "\u00a0",
  mdash: "—",
  ndash: "–",
  hellip: "…",
  copy: "©",
  reg: "®",
  trade: "™",
  times: "×",
  divide: "÷",
  plusmn: "±",
  deg: "°",
  laquo: "«",
  raquo: "»",
  lsquo: "‘",
  rsquo: "’",
  ldquo: "“",
  rdquo: "”",
  middot: "·",
  bull: "•",
  rarr: "→",
  larr: "←",
  harr: "↔",
  frac12: "½",
  frac14: "¼",
  frac34: "¾",
  sup2: "²",
  sup3: "³",
};

function decodeCodePoint(code: number, fallback: string): string {
  // `String.fromCodePoint` throws on values outside Unicode, and a note may
  // legitimately contain a malformed numeric entity such as `&#999999999;`.
  if (!Number.isInteger(code) || code < 0 || code > 0x10ffff) return fallback;
  return String.fromCodePoint(code);
}

export function decodeEntities(text: string): string {
  return text
    .replace(/&([a-zA-Z][a-zA-Z0-9]+);/g, (match, name: string) => ENTITIES[name.toLowerCase()] ?? match)
    .replace(/&#(\d+);/g, (match, raw: string) => decodeCodePoint(Number(raw), match))
    .replace(/&#x([0-9a-fA-F]+);/g, (match, raw: string) => decodeCodePoint(parseInt(raw, 16), match));
}
