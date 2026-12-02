// Pure, dependency-free converters that turn common document formats into
// Inkdown's `.inkdown` JSON. Browser UI lives in app.js; tests import this file
// directly under Node.

const MAX_ZIP_ENTRY_BYTES = 50 * 1024 * 1024;
const MAX_ZIP_TOTAL_BYTES = 150 * 1024 * 1024;

// MARK: - Small utilities

const HTML_ENTITIES = {
  amp: "&", lt: "<", gt: ">", quot: "\"", apos: "'", nbsp: "\u00A0",
  copy: "\u00A9", reg: "\u00AE", trade: "\u2122", mdash: "\u2014",
  ndash: "\u2013", hellip: "\u2026", times: "\u00D7", divide: "\u00F7",
  plusmn: "\u00B1", ne: "\u2260", le: "\u2264", ge: "\u2265",
  larr: "\u2190", rarr: "\u2192", uarr: "\u2191", darr: "\u2193",
  alpha: "\u03B1", beta: "\u03B2", gamma: "\u03B3", delta: "\u03B4",
  pi: "\u03C0", sigma: "\u03C3", omega: "\u03C9", infin: "\u221E",
  laquo: "\u00AB", raquo: "\u00BB", ldquo: "\u201C", rdquo: "\u201D",
  lsquo: "\u2018", rsquo: "\u2019", bull: "\u2022", dagger: "\u2020",
  deg: "\u00B0", micro: "\u00B5", para: "\u00B6", middot: "\u00B7",
  eacute: "\u00E9", egrave: "\u00E8", agrave: "\u00E0", ccedil: "\u00E7",
  uuml: "\u00FC", ouml: "\u00F6", auml: "\u00E4", szlig: "\u00DF",
};

function normalizeNewlines(text) {
  return String(text).replace(/\r\n?/g, "\n");
}

function decodeEntities(text) {
  return String(text).replace(/&(#x[0-9a-fA-F]+|#[0-9]+|[A-Za-z][A-Za-z0-9]+);/g, (match, body) => {
    if (body[0] === "#") {
      const value = body[1] === "x" || body[1] === "X"
        ? parseInt(body.slice(2), 16)
        : parseInt(body.slice(1), 10);
      try {
        return Number.isFinite(value) ? String.fromCodePoint(value) : match;
      } catch {
        return match;
      }
    }
    const named = HTML_ENTITIES[body.toLowerCase()];
    return named === undefined ? match : named;
  });
}

function decodeText(bytes) {
  let data = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  if (data.length >= 2 && data[0] === 0xFF && data[1] === 0xFE) {
    return new TextDecoder("utf-16le").decode(data.subarray(2));
  }
  if (data.length >= 2 && data[0] === 0xFE && data[1] === 0xFF) {
    return new TextDecoder("utf-16be").decode(data.subarray(2));
  }
  if (data.length >= 3 && data[0] === 0xEF && data[1] === 0xBB && data[2] === 0xBF) {
    data = data.subarray(3);
  }
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(data);
  } catch {
    try {
      return new TextDecoder("windows-1252").decode(data);
    } catch {
      return new TextDecoder("iso-8859-1").decode(data);
    }
  }
}

function extensionOf(fileName) {
  const clean = String(fileName || "").split(/[\\/]/).pop();
  const dot = clean.lastIndexOf(".");
  return dot < 0 ? "" : clean.slice(dot + 1).toLowerCase();
}

function baseName(fileName) {
  const clean = String(fileName || "").split(/[\\/]/).pop();
  const dot = clean.lastIndexOf(".");
  return (dot <= 0 ? clean : clean.slice(0, dot)).trim();
}

function cleanTitle(title, fallback = "Untitled") {
  const clean = String(title || "")
    .replace(/[\u0000-\u001F\u007F]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  if (!clean) return fallback;
  return clean.length > 160 ? clean.slice(0, 160).trim() : clean;
}

function safeFilename(title, fallback = "Untitled") {
  const clean = cleanTitle(title, fallback)
    .replace(/[\\/:*?"<>|]/g, "-")
    .replace(/^\.+/, "")
    .replace(/\s+/g, " ")
    .trim();
  return (clean || fallback).slice(0, 120);
}

function escapeMarkdownText(text) {
  return String(text)
    .replace(/([\\`*_[\]<>#|~!])/g, "\\$1")
    .replace(/^(\s*)([-+])(?=\s)/gm, "$1\\$2")
    .replace(/^(\s*)(\d+)(\.)(?=\s)/gm, "$1$2\\$3");
}

function collapseWhitespace(text) {
  return String(text).replace(/\s+/g, " ");
}

function wrapWithMarker(text, marker) {
  if (!text.trim()) return text;
  const leading = text.match(/^\s*/)[0];
  const trailing = text.match(/\s*$/)[0];
  const core = text.slice(leading.length, text.length - trailing.length);
  if (!core) return text;
  return `${leading}${marker}${core}${marker}${trailing}`;
}

function inlineCode(text) {
  const longest = Math.max(0, ...(String(text).match(/`+/g) || []).map((run) => run.length));
  const ticks = "`".repeat(longest + 1);
  const pad = text.startsWith("`") || text.endsWith("`") ? " " : "";
  return `${ticks}${pad}${text}${pad}${ticks}`;
}

function fencedCode(content, language = "") {
  const value = String(content).replace(/^\n+/, "").replace(/\n+$/, "");
  const longest = Math.max(0, ...(value.match(/`+/g) || []).map((run) => run.length));
  const fence = "`".repeat(Math.max(3, longest + 1));
  return `${fence}${language}\n${value}\n${fence}`;
}

function markdownTable(rows) {
  const clean = rows
    .map((row) => row.map((cell) => String(cell ?? "").trim()))
    .filter((row) => row.some((cell) => cell !== ""));
  if (!clean.length) return "";
  const width = Math.max(...clean.map((row) => row.length));
  const padded = clean.map((row) => [...row, ...Array(width - row.length).fill("")]);
  const escapeCell = (cell) => cell
    .replace(/\\/g, "\\\\")
    .replace(/\|/g, "\\|")
    .replace(/\n+/g, "<br>");
  const renderRow = (row) => `| ${row.map(escapeCell).join(" | ")} |`;
  const header = padded[0];
  return [
    renderRow(header),
    `| ${Array(width).fill("---").join(" | ")} |`,
    ...padded.slice(1).map(renderRow),
  ].join("\n");
}

function plainInline(text) {
  return cleanTitle(
    decodeEntities(String(text))
      .replace(/<[^>]+>/g, "")
      .replace(/!\[([^\]]*)\]\([^)]*\)/g, "$1")
      .replace(/\[([^\]]+)\]\([^)]*\)/g, "$1")
      .replace(/\[\[([^\]|]+)(?:\|([^\]]+))?\]\]/g, (_, target, alias) => alias || target)
      .replace(/[*_~`#]/g, "")
  );
}

// MARK: - Frontmatter

function yamlScalar(value) {
  let result = String(value).trim();
  if ((result.startsWith("\"") && result.endsWith("\"")) ||
      (result.startsWith("'") && result.endsWith("'"))) {
    result = result.slice(1, -1);
  }
  if (result.startsWith("[") && result.endsWith("]")) {
    return result.slice(1, -1)
      .split(",")
      .map((part) => yamlScalar(part))
      .filter((part) => part !== "")
      .join(", ");
  }
  return result;
}

function parseYamlBlock(lines, baseIndent = 0) {
  const properties = {};
  let index = 0;
  while (index < lines.length) {
    const raw = lines[index];
    const trimmed = raw.trim();
    const indent = raw.match(/^\s*/)[0].length;
    if (!trimmed || trimmed.startsWith("#")) {
      index++;
      continue;
    }
    if (indent < baseIndent) break;

    const match = raw.match(/^\s*([^:#][^:]*?):\s*(.*)$/);
    if (!match) {
      index++;
      continue;
    }
    const key = match[1].trim();
    const value = match[2].trim();

    if (value === "|" || value === ">") {
      const block = [];
      index++;
      while (index < lines.length) {
        const line = lines[index];
        if (line.trim() && line.match(/^\s*/)[0].length <= indent) break;
        block.push(line.trim());
        index++;
      }
      properties[key] = block.join(value === ">" ? " " : "\n").trim();
      continue;
    }

    if (value === "") {
      const nested = [];
      let lookahead = index + 1;
      while (lookahead < lines.length) {
        const line = lines[lookahead];
        if (line.trim() && line.match(/^\s*/)[0].length <= indent) break;
        nested.push(line);
        lookahead++;
      }
      const nonBlank = nested.filter((line) => line.trim());
      const listMatches = nonBlank.map((line) => line.match(/^\s*-\s+(.*)$/));
      if (nonBlank.length && listMatches.every(Boolean)) {
        properties[key] = listMatches.map((m) => yamlScalar(m[1])).join(", ");
      } else if (nonBlank.length) {
        const child = parseYamlBlock(nested, indent + 1);
        for (const [childKey, childValue] of Object.entries(child)) {
          properties[`${key}.${childKey}`] = childValue;
        }
      } else {
        properties[key] = "";
      }
      index = lookahead;
      continue;
    }

    properties[key] = yamlScalar(value);
    index++;
  }
  return properties;
}

function parseFrontmatter(text) {
  const lines = normalizeNewlines(text).split("\n");
  if (lines[0]?.trim() !== "---") {
    return { body: text, frontmatter: undefined, title: undefined };
  }
  let closing = -1;
  for (let index = 1; index < lines.length; index++) {
    const trimmed = lines[index].trim();
    if (trimmed === "---" || trimmed === "...") {
      closing = index;
      break;
    }
  }
  if (closing < 0) {
    return { body: text, frontmatter: undefined, title: undefined };
  }
  const properties = parseYamlBlock(lines.slice(1, closing));
  const body = lines.slice(closing + 1).join("\n").replace(/^\n+/, "");
  let title;
  for (const [key, value] of Object.entries(properties)) {
    if (key.toLowerCase() === "title" && String(value).trim()) {
      title = String(value).trim();
    }
  }
  return {
    body,
    frontmatter: Object.keys(properties).length ? properties : undefined,
    title,
  };
}

// MARK: - Markdown and plain text

function convertMarkdown(name, bytes) {
  const text = normalizeNewlines(decodeText(bytes)).replace(/^\uFEFF/, "");
  const parsed = parseFrontmatter(text);
  let title = parsed.title;
  if (!title) {
    const heading = parsed.body.match(/^#{1,6}\s+(.+?)\s*#*\s*$/m);
    if (heading) title = plainInline(heading[1]);
  }
  return {
    title: title || baseName(name),
    markdown: parsed.body,
    frontmatter: parsed.frontmatter,
  };
}

function convertPlainText(name, bytes) {
  const text = normalizeNewlines(decodeText(bytes)).replace(/^\uFEFF/, "");
  return { title: baseName(name), markdown: text.trim() };
}

// MARK: - HTML and XML parsing

const HTML_VOID = new Set([
  "area", "base", "br", "col", "embed", "hr", "img", "input", "link",
  "meta", "param", "source", "track", "wbr",
]);

const HTML_BLOCK = new Set([
  "address", "article", "aside", "blockquote", "center", "dd", "details", "div",
  "dl", "dt", "fieldset", "figcaption", "figure", "footer", "form", "h1", "h2",
  "h3", "h4", "h5", "h6", "header", "hr", "li", "main", "nav", "ol", "p", "pre",
  "section", "summary", "table", "tbody", "td", "tfoot", "th", "thead", "tr", "ul",
]);

function parseAttributes(raw, lowercase = true) {
  const attributes = {};
  const pattern = /([^\s=/>]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?/g;
  let match;
  while ((match = pattern.exec(raw))) {
    const key = lowercase ? match[1].toLowerCase() : match[1];
    attributes[key] = decodeEntities(match[2] ?? match[3] ?? match[4] ?? "");
  }
  return attributes;
}

function appendNodeText(parent, raw) {
  if (!raw) return;
  parent.children.push({ text: raw });
}

function closeHtmlishTag(stack, tag) {
  for (let index = stack.length - 1; index > 0; index--) {
    if (stack[index].tag === tag) {
      stack.length = index;
      return;
    }
  }
}

function parseHTML(source) {
  const root = { tag: "#root", attrs: {}, children: [] };
  const stack = [root];
  const cleaned = String(source)
    .replace(/<!--[\s\S]*?-->/g, "")
    .replace(/<!DOCTYPE[^>]*>/gi, "")
    .replace(/<\?[\s\S]*?\?>/g, "");
  const pattern = /<\/?([A-Za-z][A-Za-z0-9:-]*)((?:"[^"]*"|'[^']*'|[^>])*)>/g;
  let lastIndex = 0;
  let match;

  while ((match = pattern.exec(cleaned))) {
    if (match.index > lastIndex) {
      appendNodeText(stack[stack.length - 1], cleaned.slice(lastIndex, match.index));
    }
    const whole = match[0];
    const tag = match[1].toLowerCase();
    const body = match[2] || "";
    lastIndex = pattern.lastIndex;

    if (whole.startsWith("</")) {
      closeHtmlishTag(stack, tag);
      continue;
    }

    // Tolerate the most common implied end tags in HTML.
    if (HTML_BLOCK.has(tag)) {
      while (stack.length > 1 && stack[stack.length - 1].tag === "p") stack.pop();
    }
    if (tag === "li") {
      while (stack.length > 1 && stack[stack.length - 1].tag === "li") stack.pop();
    }
    if (tag === "tr") {
      while (stack.length > 1 && ["td", "th", "tr"].includes(stack[stack.length - 1].tag)) stack.pop();
    }
    if (tag === "td" || tag === "th") {
      while (stack.length > 1 && ["td", "th"].includes(stack[stack.length - 1].tag)) stack.pop();
    }
    if (tag === "dt" || tag === "dd") {
      while (stack.length > 1 && ["dt", "dd"].includes(stack[stack.length - 1].tag)) stack.pop();
    }

    const node = { tag, attrs: parseAttributes(body), children: [] };
    stack[stack.length - 1].children.push(node);
    const selfClosing = /\/\s*$/.test(body);
    if (!selfClosing && !HTML_VOID.has(tag)) stack.push(node);
  }
  if (lastIndex < cleaned.length) {
    appendNodeText(stack[stack.length - 1], cleaned.slice(lastIndex));
  }
  return root;
}

function parseXML(source) {
  const root = { tag: "#root", attrs: {}, children: [] };
  const stack = [root];
  const cleaned = String(source).replace(/<!--[\s\S]*?-->/g, "").replace(/<\?[\s\S]*?\?>/g, "");
  const pattern = /<\/?([A-Za-z_][A-Za-z0-9_.:-]*)((?:"[^"]*"|'[^']*'|[^>])*)>/g;
  let lastIndex = 0;
  let match;

  while ((match = pattern.exec(cleaned))) {
    if (match.index > lastIndex) {
      appendNodeText(stack[stack.length - 1], cleaned.slice(lastIndex, match.index));
    }
    const whole = match[0];
    const tag = match[1];
    const body = match[2] || "";
    lastIndex = pattern.lastIndex;

    if (whole.startsWith("</")) {
      for (let index = stack.length - 1; index > 0; index--) {
        if (stack[index].tag === tag) {
          stack.length = index;
          break;
        }
      }
      continue;
    }

    const node = { tag, attrs: parseAttributes(body, false), children: [] };
    stack[stack.length - 1].children.push(node);
    if (!/\/\s*$/.test(body)) stack.push(node);
  }
  if (lastIndex < cleaned.length) {
    appendNodeText(stack[stack.length - 1], cleaned.slice(lastIndex));
  }
  return root;
}

function findFirst(node, tag) {
  for (const child of node.children || []) {
    if (child.tag === tag) return child;
    if (child.children) {
      const found = findFirst(child, tag);
      if (found) return found;
    }
  }
  return null;
}

function findAll(node, tag, result = []) {
  for (const child of node.children || []) {
    if (child.tag === tag) result.push(child);
    if (child.children) findAll(child, tag, result);
  }
  return result;
}

function rawTextContent(node) {
  if (node.text !== undefined) return node.text;
  if (node.tag === "br") return "\n";
  return (node.children || []).map(rawTextContent).join("");
}

function plainTextContent(node) {
  return collapseWhitespace(decodeEntities(rawTextContent(node))).trim();
}

function htmlTitle(tree) {
  const titleNode = findFirst(tree, "title");
  if (titleNode) {
    const value = plainTextContent(titleNode);
    if (value) return value;
  }
  const heading = findFirst(tree, "h1");
  return heading ? plainTextContent(heading) : undefined;
}

const HTML_SKIP = new Set([
  "head", "title", "script", "style", "noscript", "template", "svg", "canvas",
  "iframe", "object", "embed", "form", "input", "button", "select", "textarea",
  "audio", "video", "map", "meta", "link",
]);

function stashBlock(state, text) {
  const key = `\uE000${state.stash.length}\uE001`;
  state.stash.push(text);
  return key;
}

function renderHtmlChildren(children, state) {
  return (children || []).map((child) => renderHtmlNode(child, state)).join("");
}

function renderHtmlList(node, state, depth) {
  const ordered = node.tag === "ol";
  let number = parseInt(node.attrs.start || "1", 10);
  if (!Number.isFinite(number)) number = 1;
  const lines = [];
  for (const child of node.children || []) {
    if (child.tag !== "li") continue;
    const nested = [];
    let body = "";
    for (const inner of child.children || []) {
      if (inner.tag === "ul" || inner.tag === "ol") nested.push(inner);
      else body += renderHtmlNode(inner, state);
    }
    const text = collapseWhitespace(body).trim();
    const indent = "  ".repeat(depth);
    const marker = ordered ? `${number++}. ` : "- ";
    lines.push(`${indent}${marker}${text}`);
    for (const list of nested) lines.push(...renderHtmlList(list, state, depth + 1));
  }
  return lines;
}

function htmlTable(node) {
  const rows = [];
  const collectRows = (current) => {
    for (const child of current.children || []) {
      if (child.tag === "tr") rows.push(child);
      else if (["thead", "tbody", "tfoot"].includes(child.tag)) collectRows(child);
    }
  };
  collectRows(node);
  if (!rows.length) return "";
  const table = rows.map((row) => {
    const cells = [];
    for (const cell of row.children || []) {
      if (cell.tag !== "td" && cell.tag !== "th") continue;
      cells.push(renderHtmlChildren(cell.children, { ...emptyHtmlState(), stash: [] })
        .replace(/\\\|/g, "|")
        .replace(/\s+/g, " ")
        .trim());
    }
    return cells;
  }).filter((row) => row.length);
  return table.length ? markdownTable(table) : "";
}

function emptyHtmlState() {
  return { warnings: new Set(), stash: [] };
}

function renderHtmlNode(node, state) {
  if (node.text !== undefined) {
    return escapeMarkdownText(collapseWhitespace(decodeEntities(node.text)));
  }
  const tag = node.tag;
  if (HTML_SKIP.has(tag)) return "";
  const children = () => renderHtmlChildren(node.children, state);

  if (/^h[1-6]$/.test(tag)) {
    const level = Number(tag[1]);
    return `\n\n${"#".repeat(level)} ${children().trim()}\n\n`;
  }

  switch (tag) {
    case "p":
    case "div":
    case "section":
    case "article":
    case "main":
    case "header":
    case "footer":
    case "aside":
    case "nav":
    case "address":
    case "center":
    case "fieldset":
    case "details":
    case "summary":
    case "figure":
      return `\n\n${children().trim()}\n\n`;
    case "figcaption":
      return `\n\n${wrapWithMarker(children().trim(), "*")}\n\n`;
    case "br":
      return "\n";
    case "hr":
      return "\n\n---\n\n";
    case "strong":
    case "b":
      return wrapWithMarker(children(), "**");
    case "em":
    case "i":
    case "cite":
      return wrapWithMarker(children(), "*");
    case "s":
    case "strike":
    case "del":
      return wrapWithMarker(children(), "~~");
    case "u":
    case "mark":
    case "small":
    case "span":
    case "abbr":
    case "time":
    case "sup":
    case "sub":
    case "label":
    case "font":
      return children();
    case "code":
      return inlineCode(decodeEntities(rawTextContent(node)));
    case "pre": {
      const codeNode = findFirst(node, "code");
      const raw = decodeEntities(rawTextContent(node)).replace(/^\n/, "").replace(/\n$/, "");
      const className = codeNode?.attrs?.class || node.attrs?.class || "";
      const languageMatch = className.match(/(?:language|lang)-([A-Za-z0-9_+#.-]+)/);
      return stashBlock(state, fencedCode(raw, languageMatch ? languageMatch[1] : ""));
    }
    case "blockquote": {
      const body = children().trim();
      if (!body) return "";
      return `\n\n${body.split("\n").map((line) => `> ${line}`.trimEnd()).join("\n")}\n\n`;
    }
    case "ul":
    case "ol":
      return `\n\n${renderHtmlList(node, state, 0).join("\n")}\n\n`;
    case "li":
      return children();
    case "a": {
      const label = children().trim();
      const href = (node.attrs.href || "").trim();
      if (!href || /^\s*(javascript|vbscript|data):/i.test(href)) return label;
      const destination = href.replace(/ /g, "%20");
      const safeDestination = /[()\s]/.test(destination) ? `<${destination}>` : destination;
      return label ? `[${label}](${safeDestination})` : `<${destination}>`;
    }
    case "img": {
      const src = (node.attrs.src || "").trim();
      if (!src) return "";
      if (/^\s*data:/i.test(src)) {
        state.warnings.add("Embedded data-URI images were omitted; save them into the vault's images folder instead.");
        return "";
      }
      const alt = escapeMarkdownText(node.attrs.alt || "");
      return `![${alt}](${src.replace(/ /g, "%20").replace(/\)/g, "%29")})`;
    }
    case "table": {
      const table = htmlTable(node);
      return table ? `\n\n${table}\n\n` : "";
    }
    case "dl": {
      const lines = [];
      for (const child of node.children || []) {
        if (child.tag === "dt") lines.push(`**${renderHtmlChildren(child.children, state).trim()}**`);
        else if (child.tag === "dd") lines.push(renderHtmlChildren(child.children, state).trim());
        else lines.push(renderHtmlChildren([child], state).trim());
      }
      return `\n\n${lines.filter(Boolean).join("\n\n")}\n\n`;
    }
    default:
      return children();
  }
}

function finalizeMarkdown(raw, state) {
  let markdown = String(raw)
    .replace(/[ \t]+\n/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
  state.stash.forEach((value, index) => {
    markdown = markdown.split(`\uE000${index}\uE001`).join(value);
  });
  return markdown ? `${markdown}\n` : "";
}

function convertHTML(name, bytes) {
  const source = decodeText(bytes).replace(/^\uFEFF/, "");
  const tree = parseHTML(source);
  const state = emptyHtmlState();
  const markdown = finalizeMarkdown(renderHtmlChildren(tree.children, state), state);
  return {
    title: htmlTitle(tree) || baseName(name),
    markdown,
    warnings: [...state.warnings],
  };
}

// MARK: - CSV and TSV

function detectDelimiter(text, fallback) {
  const firstLine = text.split("\n").find((line) => line.trim()) || "";
  const candidates = ["\t", ",", ";", "|"];
  let best = fallback;
  let bestCount = 0;
  for (const candidate of candidates) {
    let count = 0;
    let inQuotes = false;
    for (const char of firstLine) {
      if (char === "\"") inQuotes = !inQuotes;
      else if (char === candidate && !inQuotes) count++;
    }
    if (count > bestCount) {
      best = candidate;
      bestCount = count;
    }
  }
  return best;
}

function parseDelimited(text, delimiter) {
  const rows = [];
  let row = [];
  let field = "";
  let quoted = false;
  let index = 0;
  while (index < text.length) {
    const char = text[index];
    if (quoted) {
      if (char === "\"") {
        if (text[index + 1] === "\"") {
          field += "\"";
          index += 2;
          continue;
        }
        quoted = false;
        index++;
      } else {
        field += char;
        index++;
      }
      continue;
    }
    if (char === "\"") {
      quoted = true;
      index++;
    } else if (char === delimiter) {
      row.push(field);
      field = "";
      index++;
    } else if (char === "\n") {
      row.push(field);
      rows.push(row);
      row = [];
      field = "";
      index++;
    } else if (char === "\r") {
      index++;
    } else {
      field += char;
      index++;
    }
  }
  if (field.length || row.length) {
    row.push(field);
    rows.push(row);
  }
  return rows;
}

function convertDelimited(name, bytes) {
  const extension = extensionOf(name);
  const text = normalizeNewlines(decodeText(bytes)).replace(/^\uFEFF/, "");
  const delimiter = extension === "tsv" ? "\t" : detectDelimiter(text, ",");
  const rows = parseDelimited(text, delimiter);
  const warnings = [];
  if (rows.length && Math.max(...rows.map((row) => row.length)) < 2) {
    warnings.push("Only one column was found; the note contains a single-column table.");
  }
  return {
    title: baseName(name),
    markdown: rows.length ? markdownTable(rows) : "",
    warnings,
  };
}

// MARK: - Structured data

function convertStructured(name, bytes, language) {
  const text = normalizeNewlines(decodeText(bytes)).replace(/^\uFEFF/, "").trim();
  if (!text) return { title: baseName(name), markdown: "" };
  if (language === "json") {
    try {
      return {
        title: baseName(name),
        markdown: fencedCode(JSON.stringify(JSON.parse(text), null, 2), "json"),
      };
    } catch {
      return {
        title: baseName(name),
        markdown: fencedCode(text, "json"),
        warnings: ["The file is not valid JSON; it was kept as a code block."],
      };
    }
  }
  return { title: baseName(name), markdown: fencedCode(text, language) };
}

// MARK: - Org mode

function orgInline(text) {
  let result = String(text);
  result = result.replace(/\[\[([^\]]+)\]\[([^\]]+)\]\]/g, "[$2]($1)");
  result = result.replace(/\[\[([^\]]+)\]\]/g, (_, target) => `<${target}>`);
  result = result.replace(/(^|[\s(])=([^=\n]+)=/g, (_, lead, code) => `${lead}${inlineCode(code)}`);
  result = result.replace(/(^|[\s(])~([^~\n]+)~/g, (_, lead, code) => `${lead}${inlineCode(code)}`);
  result = result.replace(/(^|[\s(])\*([^*\n]+)\*(?=[\s.,;:!?)]|$)/g, "$1**$2**");
  result = result.replace(/(^|[\s(])\/([^/\n]+)\/(?=[\s.,;:!?)]|$)/g, "$1*$2*");
  return result;
}

function convertOrg(name, bytes) {
  const text = normalizeNewlines(decodeText(bytes)).replace(/^\uFEFF/, "");
  const lines = text.split("\n");
  const output = [];
  let title;
  let index = 0;
  while (index < lines.length) {
    const line = lines[index];
    const trimmed = line.trim();
    const titleMatch = trimmed.match(/^#\+TITLE:\s*(.+)$/i);
    if (titleMatch) {
      title = titleMatch[1].trim();
      index++;
      continue;
    }
    const sourceStart = trimmed.match(/^#\+BEGIN_SRC\s*(\S+)?/i);
    if (sourceStart) {
      const language = sourceStart[1] || "";
      const block = [];
      index++;
      while (index < lines.length && !/^#\+END_SRC/i.test(lines[index].trim())) {
        block.push(lines[index]);
        index++;
      }
      index++;
      output.push(fencedCode(block.join("\n"), language));
      continue;
    }
    const exampleStart = trimmed.match(/^#\+BEGIN_(EXAMPLE|QUOTE|VERSE)/i);
    if (exampleStart) {
      const block = [];
      index++;
      while (index < lines.length && !/^#\+END_(EXAMPLE|QUOTE|VERSE)/i.test(lines[index].trim())) {
        block.push(lines[index]);
        index++;
      }
      index++;
      if (exampleStart[1].toUpperCase() === "QUOTE") {
        output.push(block.join("\n").split("\n").map((entry) => `> ${entry}`).join("\n"));
      } else {
        output.push(fencedCode(block.join("\n")));
      }
      continue;
    }
    if (/^#\+/i.test(trimmed)) {
      index++;
      continue;
    }
    const heading = line.match(/^(\*+)\s+(.*)$/);
    if (heading) {
      output.push(`${"#".repeat(Math.min(heading[1].length, 6))} ${orgInline(heading[2])}`);
      index++;
      continue;
    }
    if (/^\s*\|/.test(line)) {
      const rows = [];
      while (index < lines.length && /^\s*\|/.test(lines[index])) {
        const cells = lines[index].trim().replace(/^\|/, "").replace(/\|$/, "").split("|");
        rows.push(cells.map((cell) => cell.trim()));
        index++;
      }
      const table = markdownTable(rows);
      if (table) output.push(table);
      continue;
    }
    const unordered = line.match(/^(\s*)[-+]\s+(.*)$/);
    if (unordered) {
      output.push(`${unordered[1]}- ${orgInline(unordered[2])}`);
      index++;
      continue;
    }
    const ordered = line.match(/^(\s*)\d+[.)]\s+(.*)$/);
    if (ordered) {
      output.push(`${ordered[1]}1. ${orgInline(ordered[2])}`);
      index++;
      continue;
    }
    output.push(orgInline(line));
    index++;
  }
  return {
    title: title || baseName(name),
    markdown: output.join("\n").replace(/\n{3,}/g, "\n\n").trim(),
  };
}

// MARK: - reStructuredText

function convertRST(name, bytes) {
  const text = normalizeNewlines(decodeText(bytes)).replace(/^\uFEFF/, "");
  const lines = text.split("\n");
  const output = [];
  const headingLevels = new Map();
  let title;

  const rstInline = (value) => value
    .replace(/`([^`<]+?)\s*<([^>]+)>`_/g, "[$1]($2)")
    .replace(/`([^`]+)`_/g, "[$1]")
    .replace(/``([^`]+)``/g, (_, code) => inlineCode(code));

  let index = 0;
  while (index < lines.length) {
    const line = lines[index];
    const next = lines[index + 1] || "";
    const isUnderline = /^([=\-~^"'`#*+])\1{2,}\s*$/.test(next);
    if (line.trim() && isUnderline && next.trim().length >= line.trim().length) {
      const marker = next.trim()[0];
      if (!headingLevels.has(marker)) headingLevels.set(marker, headingLevels.size + 1);
      const level = Math.min(headingLevels.get(marker), 6);
      const converted = rstInline(line.trim());
      if (!title) title = plainInline(converted);
      output.push(`${"#".repeat(level)} ${converted}`);
      index += 2;
      continue;
    }

    const directive = line.match(/^(\s*)\.\.\s+(code-block|code|sourcecode)::\s*(\S+)?/);
    if (directive) {
      const language = directive[3] || "";
      const block = [];
      index++;
      while (index < lines.length) {
        const entry = lines[index];
        if (entry.trim() && !entry.startsWith("   ") && !entry.startsWith("\t")) break;
        block.push(entry.replace(/^   /, "").replace(/^\t/, ""));
        index++;
      }
      output.push(fencedCode(block.join("\n"), language));
      continue;
    }

    const quote = line.match(/^(\s*)\.\.\s+(note|warning|tip|important|caution)::\s*(.*)$/i);
    if (quote) {
      output.push(`> **${quote[2][0].toUpperCase()}${quote[2].slice(1)}:** ${quote[3]}`);
      index++;
      continue;
    }

    if (/^\s*\.\.\s+/.test(line)) {
      index++;
      continue;
    }

    output.push(rstInline(line));
    index++;
  }

  return {
    title: title || baseName(name),
    markdown: output.join("\n").replace(/\n{3,}/g, "\n\n").trim(),
  };
}

// MARK: - LaTeX

function latexInline(source) {
  const math = [];
  let result = String(source);
  result = result.replace(
    /\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\]|\\\(([\s\S]+?)\\\)|\$([^$\n]+?)\$/g,
    (_, displayBlock, bracketBlock, parenInline, inline) => {
      const inner = displayBlock ?? bracketBlock ?? parenInline ?? inline;
      const display = displayBlock !== undefined || bracketBlock !== undefined;
      math.push(display ? `$$\n${inner.trim()}\n$$` : `$${inner.trim()}$`);
      return `\uE100${math.length - 1}\uE101`;
    }
  );
  result = result
    .replace(/\\href\s*\{([^{}]*)\}\s*\{([^{}]*)\}/g, "[$2]($1)")
    .replace(/\\url\s*\{([^{}]*)\}/g, "<$1>")
    .replace(/\\includegraphics\s*(?:\[[^\]]*\])?\s*\{([^{}]*)\}/g, "![]($1)")
    .replace(/\\textbf\s*\{([^{}]*)\}/g, "**$1**")
    .replace(/\\(?:textit|emph)\s*\{([^{}]*)\}/g, "*$1*")
    .replace(/\\texttt\s*\{([^{}]*)\}/g, "`$1`")
    .replace(/\\textsc\s*\{([^{}]*)\}/g, "$1")
    .replace(/\\footnote\s*\{([^{}]*)\}/g, " ($1)")
    .replace(/\\cite\w*\s*\{([^{}]*)\}/g, "[$1]")
    .replace(/\\(?:label|index|ref|eqref)\s*\{[^{}]*\}/g, "")
    .replace(/\\[a-zA-Z]+\*?(?:\[[^\]]*\])?/g, "")
    .replace(/\\\\/g, "  \n")
    .replace(/[{}]/g, "")
    .replace(/\\([%&_#${}])/g, "$1")
    .replace(/~/g, " ")
    .replace(/---/g, "\u2014")
    .replace(/--/g, "\u2013");
  result = result.replace(/\uE100(\d+)\uE101/g, (_, position) => math[Number(position)]);
  return result.trim();
}

function convertLaTeX(name, bytes) {
  let text = normalizeNewlines(decodeText(bytes)).replace(/^\uFEFF/, "");
  let title;
  const titleMatch = text.match(/\\title\s*\{([^{}]*)\}/);
  if (titleMatch) title = latexInline(titleMatch[1]);

  let body = text;
  const documentStart = body.indexOf("\\begin{document}");
  if (documentStart >= 0) body = body.slice(documentStart + "\\begin{document}".length);
  const documentEnd = body.indexOf("\\end{document}");
  if (documentEnd >= 0) body = body.slice(0, documentEnd);
  body = body.replace(/(^|[^\\])%.*$/gm, "$1");

  const lines = body.split("\n");
  const output = [];
  const listStack = [];
  let paragraph = [];
  const flush = () => {
    const value = paragraph.join(" ").trim();
    if (value) output.push(value);
    paragraph = [];
  };

  const levelMap = {
    part: 1, chapter: 1, section: 2, subsection: 3,
    subsubsection: 4, paragraph: 5, subparagraph: 6,
  };

  let index = 0;
  while (index < lines.length) {
    const line = lines[index];
    const trimmed = line.trim();
    if (!trimmed) {
      flush();
      index++;
      continue;
    }

    const verbatim = trimmed.match(/^\\begin\{(verbatim|lstlisting|minted)\}(?:\{([^}]*)\})?/);
    if (verbatim) {
      flush();
      const environment = verbatim[1];
      const language = verbatim[2] || "";
      const block = [];
      index++;
      while (index < lines.length && !lines[index].includes(`\\end{${environment}}`)) {
        block.push(lines[index]);
        index++;
      }
      index++;
      output.push(fencedCode(block.join("\n"), environment === "minted" ? language : ""));
      continue;
    }

    const heading = trimmed.match(/^\\(part|chapter|section|subsection|subsubsection|paragraph|subparagraph)\*?\s*\{([^{}]*)\}/);
    if (heading) {
      flush();
      output.push(`${"#".repeat(levelMap[heading[1]] || 2)} ${latexInline(heading[2])}`);
      index++;
      continue;
    }

    const listStart = trimmed.match(/^\\begin\{(itemize|enumerate|description)\}/);
    if (listStart) {
      flush();
      listStack.push(listStart[1] === "enumerate" ? "ordered" : "bullet");
      index++;
      continue;
    }
    const listEnd = trimmed.match(/^\\end\{(itemize|enumerate|description)\}/);
    if (listEnd) {
      flush();
      listStack.pop();
      index++;
      continue;
    }
    if (trimmed.startsWith("\\item")) {
      flush();
      const content = trimmed.replace(/^\\item\s*/, "");
      const depth = Math.max(0, listStack.length - 1);
      const marker = listStack[listStack.length - 1] === "ordered" ? "1. " : "- ";
      output.push(`${"  ".repeat(depth)}${marker}${latexInline(content)}`);
      index++;
      continue;
    }

    const mathEnvironment = trimmed.match(/^\\begin\{(equation|align|gather|eqnarray|multline)\*?\}/);
    if (mathEnvironment) {
      flush();
      const environment = mathEnvironment[1];
      const block = [];
      index++;
      while (index < lines.length &&
             !new RegExp(`\\\\end\\{${environment}\\*?\\}`).test(lines[index])) {
        block.push(lines[index]);
        index++;
      }
      index++;
      output.push(`$$\n${block.join("\n").trim()}\n$$`);
      continue;
    }

    if (/^\\begin\{/.test(trimmed) || /^\\end\{/.test(trimmed)) {
      flush();
      index++;
      continue;
    }

    const caption = trimmed.match(/^\\caption\s*\{([^{}]*)\}/);
    if (caption) {
      flush();
      output.push(`*${latexInline(caption[1])}*`);
      index++;
      continue;
    }

    if (/^\\(maketitle|tableofcontents|listoffigures|listoftables|newpage|clearpage|pagebreak|centering|noindent|vspace|hspace|label|setcounter|bibliography|bibliographystyle|printbibliography)\b/.test(trimmed)) {
      index++;
      continue;
    }

    paragraph.push(latexInline(trimmed));
    index++;
  }
  flush();

  return {
    title: title || baseName(name),
    markdown: output.filter(Boolean).join("\n\n").replace(/\n{3,}/g, "\n\n").trim(),
    warnings: ["LaTeX commands that have no Markdown equivalent were removed; images are referenced but not embedded."],
  };
}

// MARK: - RTF

function decodeCp1252Byte(byte) {
  try {
    return new TextDecoder("windows-1252").decode(Uint8Array.of(byte));
  } catch {
    return String.fromCharCode(byte);
  }
}

function convertRTF(name, bytes) {
  let source = normalizeNewlines(decodeText(bytes)).replace(/^\uFEFF/, "");
  const rtfStart = source.indexOf("{\\rtf");
  if (rtfStart >= 0) source = source.slice(rtfStart);

  const ignored = new Set([
    "fonttbl", "colortbl", "stylesheet", "info", "pict", "object", "header",
    "footer", "headerl", "headerr", "footerl", "footerr", "footnote", "listtable",
    "listoverrides", "rsidtbl", "generator", "themedata", "colorschememapping",
    "latentstyles", "datastore", "xmlnstbl", "fldinst",
  ]);

  let output = "";
  const stack = [];
  let skip = false;
  let unicodeSkip = 1;
  let index = 0;

  const append = (text) => {
    if (!skip) output += text;
  };

  while (index < source.length) {
    const char = source[index];
    if (char === "{") {
      stack.push({ skip, unicodeSkip });
      index++;
      continue;
    }
    if (char === "}") {
      const previous = stack.pop();
      if (previous) {
        skip = previous.skip;
        unicodeSkip = previous.unicodeSkip;
      }
      index++;
      continue;
    }
    if (char !== "\\") {
      if (char !== "\r" && char !== "\n") append(char);
      index++;
      continue;
    }

    index++;
    const next = source[index];
    if (next === undefined) break;

    if (next === "'") {
      const hex = source.slice(index + 1, index + 3);
      index += 3;
      if (/^[0-9a-fA-F]{2}$/.test(hex)) append(decodeCp1252Byte(parseInt(hex, 16)));
      continue;
    }
    if (next === "*") {
      skip = true;
      index++;
      continue;
    }
    if (!/[A-Za-z]/.test(next)) {
      index++;
      switch (next) {
        case "\\":
        case "{":
        case "}":
          append(next);
          break;
        case "~":
          append("\u00A0");
          break;
        case "_":
          append("-");
          break;
        case "\n":
        case "\r":
          append("\n");
          break;
        default:
          break;
      }
      continue;
    }

    let end = index;
    while (end < source.length && /[A-Za-z]/.test(source[end])) end++;
    const word = source.slice(index, end);
    let number = "";
    while (end < source.length && /[-0-9]/.test(source[end])) {
      number += source[end];
      end++;
    }
    if (source[end] === " ") end++;
    index = end;

    if (ignored.has(word)) {
      skip = true;
      continue;
    }

    switch (word) {
      case "par":
      case "pard":
        append("\n\n");
        break;
      case "line":
        append("\n");
        break;
      case "tab":
        append("\t");
        break;
      case "emdash":
        append("\u2014");
        break;
      case "endash":
        append("\u2013");
        break;
      case "bullet":
        append("\u2022");
        break;
      case "lquote":
        append("\u2018");
        break;
      case "rquote":
        append("\u2019");
        break;
      case "ldblquote":
        append("\u201C");
        break;
      case "rdblquote":
        append("\u201D");
        break;
      case "uc":
        if (number) unicodeSkip = Math.max(0, Math.abs(parseInt(number, 10)) || 1);
        break;
      case "u": {
        const code = parseInt(number, 10);
        if (Number.isFinite(code)) append(String.fromCharCode(code < 0 ? code + 65536 : code));
        for (let count = 0; count < unicodeSkip && index < source.length; count++) {
          if (source[index] === "\\" && source[index + 1] === "'") index += 4;
          else index++;
        }
        break;
      }
      default:
        break;
    }
  }

  const markdown = output
    .replace(/[ \t]+\n/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();

  return {
    title: baseName(name),
    markdown,
    warnings: ["RTF formatting such as bold, italic, colours, and tables was flattened to plain text."],
  };
}

// MARK: - ZIP reader (DOCX/ODT/EPUB)

async function inflateRaw(bytes) {
  if (typeof DecompressionStream === "undefined") {
    throw new Error("This browser cannot decompress ZIP-based files. Use a current version of Chrome, Edge, Firefox, or Safari.");
  }
  const stream = new DecompressionStream("deflate-raw");
  const writer = stream.writable.getWriter();
  writer.write(bytes);
  writer.close();
  const reader = stream.readable.getReader();
  const chunks = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    chunks.push(value);
    total += value.length;
    if (total > MAX_ZIP_ENTRY_BYTES) throw new Error("The compressed file expands beyond the supported size.");
  }
  const result = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    result.set(chunk, offset);
    offset += chunk.length;
  }
  return result;
}

async function unzip(bytes) {
  const data = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  const view = new DataView(data.buffer, data.byteOffset, data.byteLength);
  let eocd = -1;
  const stop = Math.max(0, data.length - 22 - 65535);
  for (let position = data.length - 22; position >= stop; position--) {
    if (view.getUint32(position, true) === 0x06054b50) {
      eocd = position;
      break;
    }
  }
  if (eocd < 0) throw new Error("The file is not a valid ZIP-based document.");

  const entryCount = view.getUint16(eocd + 10, true);
  const directoryOffset = view.getUint32(eocd + 16, true);
  const entries = new Map();
  let cursor = directoryOffset;
  let totalBytes = 0;

  for (let entry = 0; entry < entryCount; entry++) {
    if (view.getUint32(cursor, true) !== 0x02014b50) break;
    const flags = view.getUint16(cursor + 8, true);
    const method = view.getUint16(cursor + 10, true);
    const compressedSize = view.getUint32(cursor + 20, true);
    const uncompressedSize = view.getUint32(cursor + 24, true);
    const nameLength = view.getUint16(cursor + 28, true);
    const extraLength = view.getUint16(cursor + 30, true);
    const commentLength = view.getUint16(cursor + 32, true);
    const localOffset = view.getUint32(cursor + 42, true);
    const nameBytes = data.subarray(cursor + 46, cursor + 46 + nameLength);
    const name = new TextDecoder("utf-8").decode(nameBytes);
    cursor += 46 + nameLength + extraLength + commentLength;

    if (name.endsWith("/")) continue;
    if (flags & 0x1) throw new Error("Password-protected documents are not supported.");
    if (compressedSize === 0xFFFFFFFF || uncompressedSize === 0xFFFFFFFF) {
      throw new Error("ZIP64 documents are not supported.");
    }
    totalBytes += uncompressedSize;
    if (uncompressedSize > MAX_ZIP_ENTRY_BYTES || totalBytes > MAX_ZIP_TOTAL_BYTES) {
      throw new Error("The document is larger than the supported size.");
    }
    entries.set(name, { method, compressedSize, uncompressedSize, localOffset });
  }

  const getBytes = async (name) => {
    const entry = entries.get(name);
    if (!entry) throw new Error(`The archive does not contain ${name}.`);
    const local = entry.localOffset;
    if (view.getUint32(local, true) !== 0x04034b50) {
      throw new Error("The ZIP directory is damaged.");
    }
    const localNameLength = view.getUint16(local + 26, true);
    const localExtraLength = view.getUint16(local + 28, true);
    const start = local + 30 + localNameLength + localExtraLength;
    const compressed = data.subarray(start, start + entry.compressedSize);
    if (entry.method === 0) return compressed;
    if (entry.method === 8) return inflateRaw(compressed);
    throw new Error("This archive uses an unsupported compression method.");
  };

  return {
    names: [...entries.keys()],
    has: (name) => entries.has(name),
    getBytes,
    getText: async (name) => decodeText(await getBytes(name)),
  };
}

// MARK: - DOCX

function docxRuns(node, style, state, runs) {
  for (const child of node.children || []) {
    if (child.text !== undefined) {
      runs.push({ text: decodeEntities(child.text), bold: style.bold, italic: style.italic });
      continue;
    }
    if (child.tag === "w:r") {
      const properties = findFirst(child, "w:rPr");
      const nextStyle = {
        bold: style.bold || hasWordFlag(properties, "w:b"),
        italic: style.italic || hasWordFlag(properties, "w:i"),
      };
      docxRuns(child, nextStyle, state, runs);
      continue;
    }
    switch (child.tag) {
      case "w:t":
        runs.push({ text: decodeEntities(rawTextContent(child)), bold: style.bold, italic: style.italic });
        break;
      case "w:tab":
        runs.push({ text: "\t", bold: style.bold, italic: style.italic });
        break;
      case "w:br":
      case "w:cr":
        runs.push({ text: "\n", bold: style.bold, italic: style.italic });
        break;
      case "w:noBreakHyphen":
        runs.push({ text: "-", bold: style.bold, italic: style.italic });
        break;
      case "w:softHyphen":
        break;
      case "w:drawing":
      case "w:pict":
        state.images++;
        break;
      case "w:hyperlink":
        state.links++;
        docxRuns(child, style, state, runs);
        break;
      case "w:instrText":
      case "w:delText":
        break;
      default:
        docxRuns(child, style, state, runs);
        break;
    }
  }
}

function hasWordFlag(properties, tag) {
  if (!properties) return false;
  const flag = findFirst(properties, tag);
  if (!flag) return false;
  const value = flag.attrs["w:val"];
  return value === undefined || !["0", "false", "off"].includes(String(value).toLowerCase());
}

function docxParagraphText(paragraph, state) {
  const runs = [];
  docxRuns(paragraph, { bold: false, italic: false }, state, runs);
  const segments = [];
  for (const run of runs) {
    if (!run.text) continue;
    const key = `${run.bold}|${run.italic}`;
    const last = segments[segments.length - 1];
    if (last && last.key === key) last.text += run.text;
    else segments.push({ key, text: run.text, bold: run.bold, italic: run.italic });
  }
  let result = "";
  for (const segment of segments) {
    let text = escapeMarkdownText(segment.text);
    if (segment.bold && segment.italic) text = wrapWithMarker(text, "***");
    else if (segment.bold) text = wrapWithMarker(text, "**");
    else if (segment.italic) text = wrapWithMarker(text, "*");
    result += text;
  }
  return result.replace(/[ \t]+\n/g, "\n").trim();
}

function docxParagraph(paragraph, state) {
  const text = docxParagraphText(paragraph, state);
  if (!text) return "";
  const styleNode = findFirst(paragraph, "w:pStyle");
  const style = styleNode?.attrs?.["w:val"] || "";
  const headingMatch = style.match(/heading\s*([1-6])/i) || style.match(/^([1-6])$/);
  const isTitle = /^(title|subtitle)$/i.test(style);
  const level = headingMatch ? Number(headingMatch[1]) : (isTitle ? 1 : 0);

  if (level) {
    if (!state.titleCandidate) state.titleCandidate = plainInline(text);
    return `${"#".repeat(Math.min(level, 6))} ${text}`;
  }
  if (/quote/i.test(style)) return `> ${text}`;
  if (/caption/i.test(style)) return `*${text}*`;
  if (findFirst(paragraph, "w:numPr")) return `- ${text}`;
  return text;
}

function directDescendants(node, tag) {
  const result = [];
  for (const child of node.children || []) {
    if (child.tag === tag) result.push(child);
    else if (child.tag === "w:tbl") continue;
    else result.push(...directDescendants(child, tag));
  }
  return result;
}

function docxTable(table) {
  const rows = directDescendants(table, "w:tr")
    .map((row) => directDescendants(row, "w:tc")
      .map((cell) => findAll(cell, "w:p")
        .map((paragraph) => {
          const runs = [];
          docxRuns(paragraph, { bold: false, italic: false }, { images: 0, links: 0 }, runs);
          return runs.map((run) => run.text).join("");
        })
        .join(" ")
        .replace(/\s+/g, " ")
        .trim()))
    .filter((row) => row.length);
  return rows.length ? markdownTable(rows) : "";
}

function docxWalk(node, state) {
  for (const child of node.children || []) {
    if (child.tag === "w:p") {
      const block = docxParagraph(child, state);
      if (block) state.blocks.push(block);
    } else if (child.tag === "w:tbl") {
      const table = docxTable(child);
      if (table) state.blocks.push(table);
    } else {
      // Descend through w:document, w:body, content controls, and other
      // wrappers so paragraphs are not hidden by an unexpected container.
      docxWalk(child, state);
    }
  }
}

async function convertDOCX(name, bytes) {
  const archive = await unzip(bytes);
  if (!archive.has("word/document.xml")) {
    throw new Error("The .docx file does not contain word/document.xml.");
  }
  const documentTree = parseXML(await archive.getText("word/document.xml"));
  const state = { blocks: [], titleCandidate: null, images: 0, links: 0 };
  docxWalk(documentTree, state);

  let title;
  if (archive.has("docProps/core.xml")) {
    const core = parseXML(await archive.getText("docProps/core.xml"));
    title = plainTextContent(findFirst(core, "dc:title") || { children: [] });
  }

  const warnings = [];
  if (state.images) warnings.push(`${state.images} image(s) were omitted because a .inkdown file stores images separately.`);
  if (state.links) warnings.push("Hyperlinks were kept as text without their target addresses.");

  return {
    title: title || state.titleCandidate || baseName(name),
    markdown: state.blocks.join("\n\n").replace(/\n{3,}/g, "\n\n").trim(),
    warnings,
  };
}

// MARK: - ODT

function odtRawText(node, state) {
  let result = "";
  for (const child of node.children || []) {
    if (child.text !== undefined) {
      result += decodeEntities(child.text);
      continue;
    }
    switch (child.tag) {
      case "text:s": {
        const count = parseInt(child.attrs["text:c"] || "1", 10);
        result += " ".repeat(Number.isFinite(count) && count > 0 ? count : 1);
        break;
      }
      case "text:tab":
        result += "\t";
        break;
      case "text:line-break":
        result += "\n";
        break;
      case "draw:image":
        state.images++;
        break;
      case "text:note":
        result += " ";
        break;
      default:
        result += odtRawText(child, state);
        break;
    }
  }
  return result;
}

function odtParagraphText(node, state) {
  return escapeMarkdownText(odtRawText(node, state).replace(/[ \t]+/g, " ").replace(/\n{3,}/g, "\n\n").trim());
}

function odtListLines(list, state, depth) {
  const lines = [];
  for (const item of list.children || []) {
    if (item.tag !== "text:list-item") continue;
    let text = "";
    const nested = [];
    for (const child of item.children || []) {
      if (child.tag === "text:list") nested.push(child);
      else if (child.tag === "text:p" || child.tag === "text:h") {
        if (!text) text = odtParagraphText(child, state);
      } else {
        const more = odtParagraphText(child, state);
        if (more) text = text ? `${text} ${more}` : more;
      }
    }
    lines.push(`${"  ".repeat(depth)}- ${text}`.trimEnd());
    for (const child of nested) lines.push(...odtListLines(child, state, depth + 1));
  }
  return lines;
}

function odtTable(table, state) {
  const rows = [];
  for (const row of table.children || []) {
    if (row.tag !== "table:table-row") continue;
    const cells = [];
    for (const cell of row.children || []) {
      if (cell.tag !== "table:table-cell" && cell.tag !== "table:covered-table-cell") continue;
      const paragraphs = (cell.children || [])
        .filter((child) => child.tag === "text:p" || child.tag === "text:h")
        .map((child) => odtParagraphText(child, state))
        .filter(Boolean);
      cells.push(paragraphs.join(" "));
    }
    if (cells.length) rows.push(cells);
  }
  return rows.length ? markdownTable(rows) : "";
}

function odtWalk(node, state, depth = 0) {
  for (const child of node.children || []) {
    switch (child.tag) {
      case "text:h": {
        const level = Math.min(6, Math.max(1, parseInt(child.attrs["text:outline-level"] || "1", 10) || 1));
        const text = odtParagraphText(child, state);
        if (!text) break;
        if (!state.titleCandidate) state.titleCandidate = text.replace(/\\/g, "");
        state.blocks.push(`${"#".repeat(level)} ${text}`);
        break;
      }
      case "text:p": {
        const text = odtParagraphText(child, state);
        if (text) state.blocks.push(text);
        break;
      }
      case "text:list":
        state.blocks.push(odtListLines(child, state, depth).join("\n"));
        break;
      case "table:table": {
        const table = odtTable(child, state);
        if (table) state.blocks.push(table);
        break;
      }
      case "draw:image":
        state.images++;
        break;
      case "office:text":
      case "text:section":
      case "text:list-item":
        odtWalk(child, state, depth);
        break;
      default:
        break;
    }
  }
}

async function convertODT(name, bytes) {
  const archive = await unzip(bytes);
  if (!archive.has("content.xml")) throw new Error("The .odt file does not contain content.xml.");
  const tree = parseXML(await archive.getText("content.xml"));
  const state = { blocks: [], titleCandidate: null, images: 0 };
  const root = findFirst(tree, "office:text") || tree;
  odtWalk(root, state);

  let title;
  if (archive.has("meta.xml")) {
    const meta = parseXML(await archive.getText("meta.xml"));
    title = plainTextContent(findFirst(meta, "dc:title") || { children: [] });
  }

  const warnings = [];
  if (state.images) warnings.push(`${state.images} image(s) were omitted because a .inkdown file stores images separately.`);
  warnings.push("Bold, italic, and other ODT character styles were flattened to plain text.");

  return {
    title: title || state.titleCandidate || baseName(name),
    markdown: state.blocks.join("\n\n").replace(/\n{3,}/g, "\n\n").trim(),
    warnings,
  };
}

// MARK: - EPUB

function directoryOf(path) {
  const index = path.lastIndexOf("/");
  return index < 0 ? "" : path.slice(0, index);
}

function resolveArchivePath(baseDirectory, href) {
  let decoded = String(href).split("#")[0].split("?")[0];
  try {
    decoded = decodeURIComponent(decoded);
  } catch {
    // Keep the raw value when it is not valid percent-encoding.
  }
  const parts = `${baseDirectory ? `${baseDirectory}/` : ""}${decoded}`.split("/");
  const resolved = [];
  for (const part of parts) {
    if (!part || part === ".") continue;
    if (part === "..") resolved.pop();
    else resolved.push(part);
  }
  return resolved.join("/");
}

async function convertEPUB(name, bytes) {
  const archive = await unzip(bytes);
  let opfPath = archive.names.find((entry) => entry.toLowerCase().endsWith(".opf"));
  if (archive.has("META-INF/container.xml")) {
    const container = parseXML(await archive.getText("META-INF/container.xml"));
    let rootfile = findFirst(container, "rootfile");
    if (!rootfile) {
      rootfile = findAll(container, "rootfile")[0];
    }
    if (rootfile?.attrs?.["full-path"]) opfPath = rootfile.attrs["full-path"];
  }
  if (!opfPath || !archive.has(opfPath)) {
    throw new Error("The EPUB does not contain a readable package document (.opf).");
  }

  const opf = parseXML(await archive.getText(opfPath));
  const baseDirectory = directoryOf(opfPath);
  const metadata = findFirst(opf, "metadata") || opf;
  const titleNode = findFirst(metadata, "dc:title");
  let title = titleNode ? plainTextContent(titleNode) : undefined;

  const manifest = new Map();
  const manifestNode = findFirst(opf, "manifest");
  if (manifestNode) {
    for (const item of manifestNode.children || []) {
      if (item.tag !== "item") continue;
      const id = item.attrs.id;
      const href = item.attrs.href;
      if (id && href) manifest.set(id, { href, mediaType: item.attrs["media-type"] || "" });
    }
  }

  const spine = findFirst(opf, "spine");
  const order = [];
  if (spine) {
    for (const itemref of spine.children || []) {
      if (itemref.tag !== "itemref") continue;
      const item = manifest.get(itemref.attrs.idref);
      if (item) order.push(item);
    }
  }

  let chapters = [];
  const headings = [];
  const warnings = new Set();
  if (order.length) {
    for (const item of order) {
      if (item.mediaType && !/html|xml/i.test(item.mediaType)) continue;
      const path = resolveArchivePath(baseDirectory, item.href);
      if (!archive.has(path)) continue;
      const html = await archive.getText(path);
      const result = convertHTML(path, new TextEncoder().encode(html));
      if (result.warnings) result.warnings.forEach((warning) => warnings.add(warning));
      if (result.markdown.trim()) {
        chapters.push(result.markdown.trim());
        headings.push(result.title);
      }
      if (chapters.length >= 500) break;
    }
  }

  if (!chapters.length) {
    const fallback = archive.names
      .filter((entry) => /\.(xhtml|html|htm)$/i.test(entry))
      .sort((a, b) => a.localeCompare(b));
    for (const path of fallback) {
      const html = await archive.getText(path);
      const result = convertHTML(path, new TextEncoder().encode(html));
      if (result.warnings) result.warnings.forEach((warning) => warnings.add(warning));
      if (result.markdown.trim()) {
        chapters.push(result.markdown.trim());
        headings.push(result.title);
      }
      if (chapters.length >= 500) break;
    }
  }

  if (!chapters.length) throw new Error("No readable chapters were found in the EPUB.");
  if (!title) title = headings.find(Boolean) || baseName(name);

  return {
    title,
    markdown: chapters.join("\n\n"),
    warnings: [...warnings],
  };
}

// MARK: - Jupyter notebooks

function convertNotebook(name, bytes) {
  const text = decodeText(bytes).replace(/^\uFEFF/, "");
  let notebook;
  try {
    notebook = JSON.parse(text);
  } catch {
    throw new Error("The .ipynb file is not valid JSON.");
  }
  if (!Array.isArray(notebook.cells)) {
    throw new Error("The .ipynb file does not contain notebook cells.");
  }
  const language = notebook.metadata?.kernelspec?.language
    || notebook.metadata?.language_info?.name
    || "python";
  const parts = [];
  for (const cell of notebook.cells) {
    const source = Array.isArray(cell.source) ? cell.source.join("") : String(cell.source || "");
    if (!source.trim()) continue;
    if (cell.cell_type === "markdown") parts.push(source.trim());
    else if (cell.cell_type === "code") parts.push(fencedCode(source, language));
    else if (cell.cell_type === "raw") parts.push(source.trim());
  }
  const markdown = parts.join("\n\n");
  const heading = markdown.match(/^#{1,6}\s+(.+)$/m);
  return {
    title: heading ? plainInline(heading[1]) : baseName(name),
    markdown,
    warnings: ["Notebook outputs, attachments, and cell metadata were not included."],
  };
}

// MARK: - Inkdown pass-through

function convertInkdown(name, bytes) {
  const text = decodeText(bytes).replace(/^\uFEFF/, "");
  let document;
  try {
    document = JSON.parse(text);
  } catch {
    throw new Error("The .inkdown file is not valid JSON.");
  }
  if (!document || !Array.isArray(document.items)) {
    throw new Error("The .inkdown file does not contain a document with items.");
  }
  const paragraphs = document.items
    .map((item) => item?.kind?.paragraph?._0?.markdown)
    .filter((value) => typeof value === "string" && value.trim());
  return {
    title: document.title || baseName(name),
    markdown: paragraphs.join("\n\n"),
    raw: text.endsWith("\n") ? text : `${text}\n`,
  };
}

// MARK: - Registry and public API

const HANDLERS = {
  md: { label: "Markdown", convert: convertMarkdown },
  markdown: { label: "Markdown", convert: convertMarkdown },
  mdown: { label: "Markdown", convert: convertMarkdown },
  mkd: { label: "Markdown", convert: convertMarkdown },
  txt: { label: "Plain text", convert: convertPlainText },
  text: { label: "Plain text", convert: convertPlainText },
  log: { label: "Plain text", convert: convertPlainText },
  html: { label: "HTML", convert: convertHTML },
  htm: { label: "HTML", convert: convertHTML },
  xhtml: { label: "HTML", convert: convertHTML },
  csv: { label: "CSV", convert: convertDelimited },
  tsv: { label: "TSV", convert: convertDelimited },
  json: { label: "JSON", convert: (name, bytes) => convertStructured(name, bytes, "json") },
  yaml: { label: "YAML", convert: (name, bytes) => convertStructured(name, bytes, "yaml") },
  yml: { label: "YAML", convert: (name, bytes) => convertStructured(name, bytes, "yaml") },
  xml: { label: "XML", convert: (name, bytes) => convertStructured(name, bytes, "xml") },
  org: { label: "Org mode", convert: convertOrg },
  rst: { label: "reStructuredText", convert: convertRST },
  tex: { label: "LaTeX", convert: convertLaTeX },
  latex: { label: "LaTeX", convert: convertLaTeX },
  rtf: { label: "RTF", convert: convertRTF },
  docx: { label: "Word", convert: convertDOCX },
  odt: { label: "OpenDocument", convert: convertODT },
  epub: { label: "EPUB", convert: convertEPUB },
  ipynb: { label: "Jupyter notebook", convert: convertNotebook },
  inkdown: { label: "Inkdown", convert: convertInkdown },
};

const FORMAT_LABELS = Object.fromEntries(
  Object.entries(HANDLERS).map(([extension, handler]) => [extension, handler.label])
);

const SUPPORTED_EXTENSIONS = Object.keys(HANDLERS);

const ACCEPT_ATTRIBUTE = SUPPORTED_EXTENSIONS.map((extension) => `.${extension}`).join(",");

function formatLabel(extension) {
  return FORMAT_LABELS[String(extension).toLowerCase()] || String(extension || "unknown").toUpperCase();
}

function uuid() {
  if (globalThis.crypto?.randomUUID) return globalThis.crypto.randomUUID().toUpperCase();
  return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (char) => {
    const value = Math.floor(Math.random() * 16);
    return (char === "x" ? value : (value & 0x3) | 0x8).toString(16);
  }).toUpperCase();
}

function buildInkdownDocument({ title, markdown, frontmatter }) {
  const timestamp = new Date().toISOString().replace(/\.\d{3}Z$/, "Z");
  const document = {
    id: uuid(),
    title: cleanTitle(title),
    createdAt: timestamp,
    updatedAt: timestamp,
    items: [
      {
        id: uuid(),
        x: 96,
        y: 96,
        width: 602,
        height: 52,
        kind: {
          paragraph: {
            _0: {
              markdown: normalizeNewlines(markdown ?? ""),
              fontSize: 16,
            },
          },
        },
      },
    ],
  };
  if (frontmatter && Object.keys(frontmatter).length) {
    document.frontmatter = { ...frontmatter };
  }
  return `${JSON.stringify(document, null, 2)}\n`;
}

/**
 * Convert one file into a downloadable .inkdown document.
 * @param {string} fileName
 * @param {ArrayBuffer|Uint8Array} bytes
 * @returns {Promise<{title: string, format: string, output: string, markdown: string, warnings: string[]}>}
 */
async function convertFile(fileName, bytes) {
  const extension = extensionOf(fileName);
  const handler = HANDLERS[extension];
  if (!handler) {
    throw new Error(`Unsupported file type ${extension ? `.${extension}` : "(no extension)"}.`);
  }
  const data = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  const note = await handler.convert(fileName, data);
  const title = cleanTitle(note.title || baseName(fileName));
  const warnings = Array.isArray(note.warnings) ? note.warnings.filter(Boolean) : [];
  const output = note.raw
    ? note.raw
    : buildInkdownDocument({ title, markdown: note.markdown || "", frontmatter: note.frontmatter });
  return {
    title,
    format: extension,
    output,
    markdown: note.markdown || "",
    warnings,
  };
}

// Classic script global so index.html works from file:// as well as a server.
// converters.mjs re-exports the same object for Node tests and module users.
globalThis.InkdownConverters = {
  ACCEPT_ATTRIBUTE,
  FORMAT_LABELS,
  SUPPORTED_EXTENSIONS,
  baseName,
  buildInkdownDocument,
  cleanTitle,
  convertFile,
  decodeEntities,
  decodeText,
  extensionOf,
  formatLabel,
  normalizeNewlines,
  safeFilename,
};
