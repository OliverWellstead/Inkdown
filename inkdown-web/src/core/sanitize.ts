// Conservative HTML sanitiser for raw Markdown HTML blocks and exported notes.
// Scripts, frames, forms, event handlers, and non-web URLs never survive.

import { escapeAttribute, safeUrl } from "./inline";

const DANGEROUS_BLOCK = /<(script|style|iframe|object|embed|form|template|noscript|link|meta|base)\b[\s\S]*?(?:<\/\1\s*>|$)/gi;

const ALLOWED_TAGS = new Set([
  "a", "abbr", "article", "aside", "audio", "b", "blockquote", "br", "caption",
  "code", "dd", "del", "details", "dfn", "div", "dl", "dt", "em", "figcaption",
  "figure", "footer", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "i",
  "img", "kbd", "li", "main", "mark", "nav", "ol", "p", "pre", "q", "s",
  "section", "small", "source", "span", "strong", "sub", "summary", "sup",
  "table", "tbody", "td", "tfoot", "th", "thead", "tr", "u", "ul", "video",
]);

const VOID_TAGS = new Set(["br", "hr", "img", "source"]);

const TAG_ATTRIBUTES: Record<string, Set<string>> = {
  a: new Set(["href", "title"]),
  img: new Set(["src", "alt", "width", "height"]),
  video: new Set(["src", "controls", "muted", "loop", "poster", "preload", "width", "height"]),
  audio: new Set(["src", "controls", "loop", "preload"]),
  source: new Set(["src", "type"]),
  td: new Set(["colspan", "rowspan"]),
  th: new Set(["colspan", "rowspan", "scope"]),
  ol: new Set(["start"]),
  details: new Set(["open"]),
};

export function sanitizeHTML(html: string): string {
  const prepared = html.replace(DANGEROUS_BLOCK, "");

  return prepared.replace(
    /<\/?([A-Za-z][A-Za-z0-9-]*)((?:"[^"]*"|'[^']*'|[^>"'])*?)\s*\/?>/g,
    (match, rawName: string, rawAttributes: string) => {
      const name = rawName.toLowerCase();
      if (!ALLOWED_TAGS.has(name)) return "";
      if (match.startsWith("</")) {
        return VOID_TAGS.has(name) ? "" : `</${name}>`;
      }
      const attributeSource = rawAttributes ?? "";
      const attributes: string[] = [];
      const pattern = /([A-Za-z_:][-A-Za-z0-9_:.]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?/g;
      for (const attribute of attributeSource.matchAll(pattern)) {
        const attributeName = attribute[1].toLowerCase();
        if (attributeName.startsWith("on")) continue;
        if (attributeName === "style" || attributeName === "srcset" || attributeName === "formaction") continue;
        const allowed =
          TAG_ATTRIBUTES[name]?.has(attributeName) || attributeName === "title";
        if (!allowed) continue;
        const value = attribute[2] ?? attribute[3] ?? attribute[4] ?? "";
        if (attributeName === "href" || attributeName === "src" || attributeName === "poster") {
          const safe = safeUrl(value);
          if (!safe) continue;
          attributes.push(`${attributeName}="${escapeAttribute(safe)}"`);
          continue;
        }
        attributes.push(`${attributeName}="${escapeAttribute(value)}"`);
      }
      if (name === "a") {
        const href = attributes.find((entry) => entry.startsWith("href="));
        if (href && /^href="https?:/i.test(href)) {
          attributes.push('rel="noreferrer"', 'target="_blank"');
        }
      }
      const selfClosing = VOID_TAGS.has(name) || match.endsWith("/>");
      return `<${name}${attributes.length ? ` ${attributes.join(" ")}` : ""}${selfClosing ? " /" : ""}>`;
    },
  );
}

/** Escapes text for safe inclusion in HTML documents. */
export function escapeExport(text: string): string {
  return text
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}
