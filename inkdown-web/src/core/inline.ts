// Inline Markdown renderer, ported from MarkdownInlineHTML.swift with the same
// safety policy as the macOS exporter: only web/mail/relative destinations and
// an allowlist of formatting tags survive.

import { decodeEntities } from "./markdown";

export interface InlineOptions {
  /** Resolve a note-local image name to a data URL or object URL. */
  assetUrl?: (name: string) => string | undefined;
  /** Render math as a placeholder for KaTeX instead of literal TeX. */
  math?: "placeholder" | "literal";
}

export function escapeHTML(text: string): string {
  return text
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

export function escapeAttribute(text: string): string {
  return escapeHTML(text).replace(/'/g, "&#39;");
}

export function safeUrl(raw: string): string | null {
  const url = raw.trim();
  if (!url) return null;
  // Browsers strip tabs and newlines from URLs, so `java\nscript:` would be
  // parsed as `javascript:`. Refuse control characters instead of treating
  // the value as a harmless relative path.
  if (/[\u0000-\u001F\u007F]/.test(url)) return null;
  if (/^(https?:\/\/|mailto:)/i.test(url)) return url;
  if (/^data:image\/(?:png|jpe?g|gif|webp|avif|bmp|svg\+xml);base64,/i.test(url)) return url;
  if (/^data:image\/(?:png|jpe?g|gif|webp|avif|bmp);/i.test(url)) return url;
  if (/^blob:/i.test(url)) return url;
  if (/^[a-z][a-z0-9+.-]*:/i.test(url)) return null;
  if (url.startsWith("//")) return null;
  return url;
}

function escapeTextWithEntities(text: string): string {
  const protected_ = text.replace(/&(?:#\d+|#x[0-9a-fA-F]+|[a-zA-Z][a-zA-Z0-9]+);/g, "\uE100$&\uE101");
  return escapeHTML(protected_).replace(/\uE100([\s\S]*?)\uE101/g, "$1");
}

export function renderInline(source: string, options: InlineOptions = {}): string {
  return renderRange(source, options, 0);
}

function renderRange(source: string, options: InlineOptions, depth: number): string {
  if (depth > 12) return escapeTextWithEntities(source);
  let output = "";
  let index = 0;

  const mathMode = options.math ?? "placeholder";

  while (index < source.length) {
    const character = source[index];
    const remainder = source.slice(index);

    // Bare URLs become links.
    if (/^https?:\/\//.test(remainder)) {
      const previous = index === 0 ? "" : source[index - 1];
      if (!previous || !/[A-Za-z0-9]/.test(previous)) {
        const match = /^https?:\/\/[^\s<>"']+/.exec(remainder);
        if (match) {
          const url = match[0].replace(/[.,;:!?)"]+$/, "");
          output += `<a href="${escapeAttribute(url)}" rel="noreferrer" target="_blank">${escapeHTML(url)}</a>`;
          index += url.length;
          continue;
        }
      }
    }

    if (character === "\\") {
      const next = source.slice(index + 1);
      const math = /^\(([\s\S]*?)\)/.exec(next);
      if (math) {
        output += mathMarkup(math[1], false, mathMode);
        index += math[0].length + 1;
        continue;
      }
      if (index + 1 < source.length) {
        output += escapeTextWithEntities(source[index + 1]);
        index += 2;
        continue;
      }
      output += "\\";
      index += 1;
      continue;
    }

    if (character === "%" && source.startsWith("%%", index)) {
      const close = source.indexOf("%%", index + 2);
      if (close !== -1) {
        index = close + 2;
        continue;
      }
      output += "%%";
      index += 2;
      continue;
    }

    // Code spans.
    if (character === "`") {
      const run = /^`+/.exec(remainder);
      const marker = run ? run[0] : "`";
      const close = source.indexOf(marker, index + marker.length);
      if (close !== -1) {
        let code = source.slice(index + marker.length, close);
        if (code.length > 1 && code.startsWith(" ") && code.endsWith(" ")) {
          code = code.slice(1, -1);
        }
        output += `<code>${escapeHTML(code)}</code>`;
        index = close + marker.length;
        continue;
      }
    }

    // Inline math.
    if (character === "$" && !source.startsWith("$$", index)) {
      const close = findUnescaped(source, "$", index + 1);
      if (close !== -1 && close > index + 1) {
        output += mathMarkup(source.slice(index + 1, close), false, mathMode);
        index = close + 1;
        continue;
      }
    }

    if (character === "!" && source.startsWith("![[", index)) {
      const close = source.indexOf("]]", index + 3);
      if (close !== -1) {
        output += renderWiki(source.slice(index + 3, close), true, options);
        index = close + 2;
        continue;
      }
    }

    if (character === "[" && source.startsWith("[[", index)) {
      const close = source.indexOf("]]", index + 2);
      if (close !== -1) {
        output += renderWiki(source.slice(index + 2, close), false, options);
        index = close + 2;
        continue;
      }
    }

    if (character === "!" && source[index + 1] === "[") {
      const parsed = parseLink(source, index, true);
      if (parsed) {
        const sourceUrl = safeUrl(parsed.destination) ?? "";
        const resolved = options.assetUrl?.(stripImagesPrefix(parsed.destination)) ?? sourceUrl;
        if (resolved) {
          const title = parsed.title ? ` title="${escapeAttribute(parsed.title)}"` : "";
          output += `<img src="${escapeAttribute(resolved)}" alt="${escapeAttribute(parsed.label)}"${title} loading="lazy">`;
        } else {
          output += `<span class="missing-image">${escapeHTML(parsed.label || "image")}</span>`;
        }
        index = parsed.next;
        continue;
      }
    }

    if (character === "[") {
      const footnote = /^\[\^([^\]]+)\]/.exec(remainder);
      if (footnote) {
        output += `<sup class="footnote-ref"><a href="#fn-${escapeAttribute(footnote[1])}">${escapeHTML(footnote[1])}</a></sup>`;
        index += footnote[0].length;
        continue;
      }
      const parsed = parseLink(source, index, false);
      if (parsed) {
        const destination = safeUrl(parsed.destination);
        const title = parsed.title ? ` title="${escapeAttribute(parsed.title)}"` : "";
        const label = renderRange(parsed.label, options, depth + 1);
        if (!destination) {
          output += label;
        } else {
          const external = /^https?:\/\//i.test(destination);
          output += `<a href="${escapeAttribute(destination)}"${title}${external ? ' rel="noreferrer" target="_blank"' : ""}>${label}</a>`;
        }
        index = parsed.next;
        continue;
      }
    }

    if (character === "<") {
      const rendered = renderAngle(source, index);
      if (rendered) {
        output += rendered.html;
        index = rendered.next;
        continue;
      }
    }

    if (character === "#") {
      const previous = index === 0 ? "" : source[index - 1];
      if (!previous || !/[\w#!/]/.test(previous)) {
        const match = /^#([A-Za-z][A-Za-z0-9_/-]*)/.exec(remainder);
        if (match) {
          const tag = match[1].toLowerCase();
          output += `<a class="tag" href="#tag/${encodeURIComponent(tag)}" data-tag="${escapeAttribute(tag)}">#${escapeHTML(match[1])}</a>`;
          index += match[0].length;
          continue;
        }
      }
      output += "#";
      index += 1;
      continue;
    }

    // Delimited formatting. Longest markers must be tried first.
    const marker = matchMarker(source, index);
    if (marker) {
      const close = findClosing(source, marker.marker, index + marker.marker.length, marker.boundary);
      if (close !== -1) {
        const inner = source.slice(index + marker.marker.length, close);
        if (inner.length) {
          output += `${marker.open}${renderRange(inner, options, depth + 1)}${marker.close}`;
          index = close + marker.marker.length;
          continue;
        }
      }
    }

    if (character === "\n") {
      output += "<br>";
      index += 1;
      continue;
    }

    // Plain run up to the next interesting character.
    let end = index;
    while (end < source.length) {
      const ch = source[end];
      if ("\\`$*_~^=[]!<#\n%".includes(ch)) break;
      end += 1;
    }
    if (end === index) {
      output += escapeTextWithEntities(character);
      index += 1;
    } else {
      output += escapeTextWithEntities(source.slice(index, end));
      index = end;
    }
  }

  return output;
}

interface Marker {
  marker: string;
  open: string;
  close: string;
  boundary?: boolean;
}

function matchMarker(source: string, index: number): Marker | null {
  const at = source.slice(index);
  if (at.startsWith("***") || at.startsWith("___")) {
    return { marker: at.slice(0, 3), open: "<strong><em>", close: "</em></strong>" };
  }
  if (at.startsWith("**") || at.startsWith("__")) {
    return { marker: at.slice(0, 2), open: "<strong>", close: "</strong>" };
  }
  if (at.startsWith("~~")) return { marker: "~~", open: "<del>", close: "</del>" };
  if (at.startsWith("==")) return { marker: "==", open: "<mark>", close: "</mark>" };
  if (at[0] === "^") return { marker: "^", open: "<sup>", close: "</sup>" };
  if (at[0] === "~") return { marker: "~", open: "<sub>", close: "</sub>" };
  if (at[0] === "*") return { marker: "*", open: "<em>", close: "</em>" };
  if (at[0] === "_") return { marker: "_", open: "<em>", close: "</em>", boundary: true };
  return null;
}

function findClosing(source: string, marker: string, from: number, boundary = false): number {
  let index = from;
  while (index < source.length) {
    const found = source.indexOf(marker, index);
    if (found === -1) return -1;
    if (source[found - 1] === "\\") {
      index = found + marker.length;
      continue;
    }
    if (boundary) {
      const before = source[found - 1] ?? "";
      const after = source[found + marker.length] ?? "";
      if (/[A-Za-z0-9]/.test(before) || /[A-Za-z0-9]/.test(after)) {
        index = found + marker.length;
        continue;
      }
    }
    return found;
  }
  return -1;
}

function findUnescaped(source: string, needle: string, from: number): number {
  let index = from;
  while (index < source.length) {
    const found = source.indexOf(needle, index);
    if (found === -1) return -1;
    if (source[found - 1] !== "\\") return found;
    index = found + 1;
  }
  return -1;
}

function mathMarkup(latex: string, display: boolean, mode: "placeholder" | "literal"): string {
  const clean = latex.trim();
  if (!clean) return "";
  if (mode === "literal") {
    return `<span class="${display ? "math-display" : "math-inline"}">${escapeHTML(display ? `\\[${clean}\\]` : `\\(${clean}\\)`)}</span>`;
  }
  return `<span class="${display ? "math-display" : "math-inline"}" data-latex="${escapeAttribute(clean)}">${escapeHTML(display ? `\\[${clean}\\]` : `\\(${clean}\\)`)}</span>`;
}

interface ParsedLink {
  label: string;
  destination: string;
  title?: string;
  next: number;
}

function parseLink(source: string, start: number, image: boolean): ParsedLink | null {
  const open = image ? 2 : 1;
  if (source[start] !== (image ? "!" : "[")) return null;
  if (image && source[start + 1] !== "[") return null;
  const labelStart = start + open;
  const bracket = source.indexOf("]", labelStart);
  if (bracket === -1) return null;
  if (source[bracket + 1] !== "(") return null;
  const destinationStart = bracket + 2;
  let depth = 1;
  let cursor = destinationStart;
  while (cursor < source.length && depth > 0) {
    if (source[cursor] === "(") depth += 1;
    if (source[cursor] === ")") depth -= 1;
    cursor += 1;
  }
  if (depth !== 0) return null;
  const close = cursor - 1;
  let raw = source.slice(destinationStart, close).trim();
  let title: string | undefined;
  if (raw.startsWith("<") && raw.includes(">")) {
    raw = raw.slice(1, raw.indexOf(">"));
  } else {
    const titleMatch = /\s+["']([\s\S]*?)["']\s*$/.exec(raw);
    if (titleMatch) {
      title = titleMatch[1];
      raw = raw.slice(0, titleMatch.index);
    }
  }
  return {
    label: source.slice(labelStart, bracket),
    destination: raw.trim(),
    ...(title ? { title } : {}),
    next: close + 1,
  };
}

function renderWiki(raw: string, embed: boolean, options: InlineOptions): string {
  const [targetPart, alias] = raw.split("|", 2);
  const target = targetPart.trim();
  if (!target) return "";
  const label = wikiLabel(raw);
  const imageMatch = /\.(png|jpe?g|gif|webp|avif|svg|bmp)$/i.exec(target.split("#")[0]);
  if (embed && imageMatch) {
    const resolved = options.assetUrl?.(target.split("/").pop() ?? target);
    if (resolved) {
      return `<img class="wiki-image" src="${escapeAttribute(resolved)}" alt="${escapeAttribute(alias || label)}" loading="lazy">`;
    }
    return `<span class="embed-link missing-image">▧ ${escapeHTML(label)}</span>`;
  }
  const className = embed ? "wikilink embed-link" : "wikilink";
  const prefix = embed ? "▧ " : "";
  return `<a class="${className}" href="#note/${encodeURIComponent(target)}" data-wikilink="${escapeAttribute(target)}">${prefix}${escapeHTML(label)}</a>`;
}

export function wikiLabel(raw: string): string {
  const parts = raw.split("|");
  if (parts.length > 1) return parts[1];
  const target = parts[0];
  const hash = target.indexOf("#");
  if (hash !== -1) {
    const note = target.slice(0, hash);
    const fragment = target.slice(hash + 1);
    return fragment.startsWith("^") ? note : `${note} › ${fragment}`;
  }
  return target;
}

function stripImagesPrefix(name: string): string {
  return name.replace(/^images\//, "").replace(/^\.?\/?/, "");
}

function renderAngle(source: string, start: number): { html: string; next: number } | null {
  const remainder = source.slice(start);
  const autolink = /^<(https?:\/\/[^>\s]+|mailto:[^>\s]+)>/.exec(remainder);
  if (autolink) {
    const url = autolink[1];
    return {
      html: `<a href="${escapeAttribute(url)}" rel="noreferrer" target="_blank">${escapeHTML(url.replace(/^mailto:/, ""))}</a>`,
      next: start + autolink[0].length,
    };
  }

  const tag = /^<\/?([A-Za-z][A-Za-z0-9-]*)((?:"[^"]*"|'[^']*'|[^>"'])*?)\s*\/?>/.exec(remainder);
  if (!tag) return null;
  const name = tag[1].toLowerCase();
  const closing = tag[0].startsWith("</");
  const allowed = new Set([
    "br", "u", "mark", "kbd", "sup", "sub", "small", "span",
    "strong", "em", "b", "i", "s", "del", "code", "a",
  ]);
  if (!allowed.has(name)) {
    // Unknown HTML is shown as text rather than injected.
    return { html: escapeHTML(tag[0]), next: start + tag[0].length };
  }
  if (closing) {
    return { html: `</${name}>`, next: start + tag[0].length };
  }
  if (name === "br") return { html: "<br>", next: start + tag[0].length };

  let attributes = "";
  if (name === "a") {
    const hrefMatch = /\bhref\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/i.exec(tag[2]);
    const href = hrefMatch ? (hrefMatch[1] ?? hrefMatch[2] ?? hrefMatch[3] ?? "") : "";
    const safe = safeUrl(href);
    if (safe) {
      attributes += ` href="${escapeAttribute(safe)}"`;
      if (/^https?:\/\//i.test(safe)) attributes += ' rel="noreferrer" target="_blank"';
    }
  }
  const titleMatch = /\btitle\s*=\s*(?:"([^"]*)"|'([^']*)')/i.exec(tag[2]);
  if (titleMatch) attributes += ` title="${escapeAttribute(titleMatch[1] ?? titleMatch[2] ?? "")}"`;
  const selfClosing = tag[0].endsWith("/>");
  return {
    html: `<${name}${attributes}${selfClosing ? " /" : ""}>`,
    next: start + tag[0].length,
  };
}

/** Plain text with entities decoded, for search and previews. */
export function textContent(html: string): string {
  return decodeEntities(html.replace(/<[^>]+>/g, " ")).replace(/\s+/g, " ").trim();
}

