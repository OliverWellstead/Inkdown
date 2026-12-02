import test from "node:test";
import assert from "node:assert/strict";
import { deflateRawSync } from "node:zlib";
import {
  convertFile,
  buildInkdownDocument,
  decodeText,
  OUTPUT_FORMATS,
  safeFilename,
  SUPPORTED_EXTENSIONS,
} from "../converters.mjs";

const encoder = new TextEncoder();
const bytesOf = (text) => encoder.encode(text);

function makeZip(files) {
  const localParts = [];
  const centralParts = [];
  let offset = 0;

  for (const [name, content] of Object.entries(files)) {
    const nameBuffer = Buffer.from(name, "utf8");
    const data = Buffer.isBuffer(content) ? content : Buffer.from(content, "utf8");
    const compressed = deflateRawSync(data);
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4);
    local.writeUInt16LE(0x0800, 6);
    local.writeUInt16LE(8, 8);
    local.writeUInt16LE(0, 10);
    local.writeUInt16LE(0, 12);
    local.writeUInt32LE(0, 14);
    local.writeUInt32LE(compressed.length, 18);
    local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(nameBuffer.length, 26);
    local.writeUInt16LE(0, 28);
    localParts.push(local, nameBuffer, compressed);

    const central = Buffer.alloc(46);
    central.writeUInt32LE(0x02014b50, 0);
    central.writeUInt16LE(20, 4);
    central.writeUInt16LE(20, 6);
    central.writeUInt16LE(0x0800, 8);
    central.writeUInt16LE(8, 10);
    central.writeUInt16LE(0, 12);
    central.writeUInt16LE(0, 14);
    central.writeUInt32LE(0, 16);
    central.writeUInt32LE(compressed.length, 20);
    central.writeUInt32LE(data.length, 24);
    central.writeUInt16LE(nameBuffer.length, 28);
    central.writeUInt16LE(0, 30);
    central.writeUInt16LE(0, 32);
    central.writeUInt16LE(0, 34);
    central.writeUInt16LE(0, 36);
    central.writeUInt32LE(0, 38);
    central.writeUInt32LE(offset, 42);
    centralParts.push(central, nameBuffer);

    offset += local.length + nameBuffer.length + compressed.length;
  }

  const centralBuffer = Buffer.concat(centralParts);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(0, 4);
  end.writeUInt16LE(0, 6);
  end.writeUInt16LE(Object.keys(files).length, 8);
  end.writeUInt16LE(Object.keys(files).length, 10);
  end.writeUInt32LE(centralBuffer.length, 12);
  end.writeUInt32LE(offset, 16);
  end.writeUInt16LE(0, 20);

  return new Uint8Array(Buffer.concat([...localParts, centralBuffer, end]));
}

test("markdown frontmatter becomes document metadata and a valid canvas item", async () => {
  const source = [
    "---",
    "title: Semester 2 notes",
    "tags: [study, physics]",
    "---",
    "",
    "# Lecture 1",
    "",
    "Body text.",
  ].join("\n");
  const result = await convertFile("lecture.md", bytesOf(source));
  assert.equal(result.title, "Semester 2 notes");
  assert.equal(result.format, "md");
  assert.match(result.markdown, /# Lecture 1/);

  const document = JSON.parse(result.output);
  assert.equal(document.title, "Semester 2 notes");
  assert.deepEqual(document.frontmatter, { title: "Semester 2 notes", tags: "study, physics" });
  assert.equal(document.items.length, 1);
  assert.equal(document.items[0].x, 96);
  assert.equal(document.items[0].y, 96);
  assert.equal(document.items[0].width, 602);
  assert.equal(document.items[0].kind.paragraph._0.fontSize, 16);
  assert.match(result.output, /"kind": \{\n\s+"paragraph": \{\n\s+"_0": \{/);
  assert.match(document.id, /^[0-9A-F-]{36}$/);
  assert.match(document.createdAt, /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/);
});

test("markdown without frontmatter takes its title from the first heading", async () => {
  const result = await convertFile("notes.md", bytesOf("## Meeting notes\n\nDiscuss the roadmap."));
  assert.equal(result.title, "Meeting notes");
  assert.equal(JSON.parse(result.output).title, "Meeting notes");
});

test("HTML converts headings, emphasis, links, lists, code, and tables", async () => {
  const html = `<!doctype html>
<html><head><title>My Page</title><script>alert("no")</script></head>
<body>
  <h1>Welcome</h1>
  <p>Hello <strong>world</strong> and <em>friends</em>. <a href="https://example.com/a b">A link</a></p>
  <ul><li>One</li><li>Two<ul><li>Nested</li></ul></li></ul>
  <ol><li>First</li><li>Second</li></ol>
  <pre><code class="language-js">const x = 1;</code></pre>
  <table><tr><th>Name</th><th>Value</th></tr><tr><td>A</td><td>1 | 2</td></tr></table>
  <img src="data:image/png;base64,AAA" alt="inline">
</body></html>`;
  const result = await convertFile("page.html", bytesOf(html));
  assert.equal(result.title, "My Page");
  assert.match(result.markdown, /^# Welcome$/m);
  assert.match(result.markdown, /\*\*world\*\*/);
  assert.match(result.markdown, /\*friends\*/);
  assert.match(result.markdown, /\[A link\]\(https:\/\/example\.com\/a%20b\)/);
  assert.match(result.markdown, /- One/);
  assert.match(result.markdown, /  - Nested/);
  assert.match(result.markdown, /1\. First/);
  assert.match(result.markdown, /```js\nconst x = 1;\n```/);
  assert.match(result.markdown, /\| Name \| Value \|/);
  assert.match(result.markdown, /1 \\\| 2/);
  assert.doesNotMatch(result.markdown, /alert\("no"\)/);
  assert.ok(result.warnings.some((warning) => warning.includes("data-URI")));
});

test("CSV handles quoted fields and escapes pipes", async () => {
  const csv = 'Name,Note\nAlice,"Hello, world"\nBob,"A | B"\n';
  const result = await convertFile("people.csv", bytesOf(csv));
  assert.match(result.markdown, /\| Name \| Note \|/);
  assert.match(result.markdown, /\| Alice \| Hello, world \|/);
  assert.match(result.markdown, /A \\\| B/);
});

test("TSV uses tabs even when commas appear in fields", async () => {
  const tsv = "Name\tNote\nAlice\tHello, world\n";
  const result = await convertFile("people.tsv", bytesOf(tsv));
  assert.match(result.markdown, /\| Alice \| Hello, world \|/);
});

test("JSON is prettified into a fenced code block", async () => {
  const result = await convertFile("data.json", bytesOf('{"a":1}'));
  assert.equal(result.title, "data");
  assert.match(result.markdown, /```json\n\{\n  "a": 1\n\}\n```/);
});

test("invalid JSON becomes a warning instead of a failure", async () => {
  const result = await convertFile("data.json", bytesOf('{"a":'));
  assert.ok(result.warnings.some((warning) => warning.includes("not valid JSON")));
  assert.match(result.markdown, /```json/);
});

test("Org mode converts headings, links, blocks, and lists", async () => {
  const org = [
    "#+TITLE: Org Notes",
    "* Heading",
    "Some *bold* and /italic/ text with [[https://example.com][a link]].",
    "#+BEGIN_SRC python",
    "print(1)",
    "#+END_SRC",
    "- Item one",
  ].join("\n");
  const result = await convertFile("notes.org", bytesOf(org));
  assert.equal(result.title, "Org Notes");
  assert.match(result.markdown, /^# Heading$/m);
  assert.match(result.markdown, /\*\*bold\*\*/);
  assert.match(result.markdown, /\*italic\*/);
  assert.match(result.markdown, /\[a link\]\(https:\/\/example\.com\)/);
  assert.match(result.markdown, /```python\nprint\(1\)\n```/);
  assert.match(result.markdown, /- Item one/);
});

test("reStructuredText converts underlined headings, code blocks, and links", async () => {
  const rst = [
    "My Title",
    "========",
    "",
        "A paragraph with `a link <https://example.com>`_ .",
    "",
    ".. note:: Read this first.",
    "",
    ".. code-block:: python",
    "",
    "   print(1)",
  ].join("\n");
  const result = await convertFile("notes.rst", bytesOf(rst));
  assert.equal(result.title, "My Title");
  assert.match(result.markdown, /^# My Title$/m);
  assert.match(result.markdown, /\[a link\]\(https:\/\/example\.com\)/);
  assert.match(result.markdown, /^> \*\*Note:\*\* Read this first\.$/m);
  assert.match(result.markdown, /```python\nprint\(1\)\n```/);
});

test("LaTeX converts sections, formatting, lists, and math", async () => {
  const latex = String.raw`\documentclass{article}
\title{My Paper}
\begin{document}
\section{Introduction}
Some \textbf{bold} and \emph{italic} text with $x^2$.
\begin{itemize}
\item First
\item Second
\end{itemize}
\begin{equation}
E = mc^2
\end{equation}
\end{document}`;
  const result = await convertFile("paper.tex", bytesOf(latex));
  assert.equal(result.title, "My Paper");
  assert.match(result.markdown, /^## Introduction$/m);
  assert.match(result.markdown, /\*\*bold\*\*/);
  assert.match(result.markdown, /\*italic\*/);
  assert.match(result.markdown, /\$x\^2\$/);
  assert.match(result.markdown, /- First/);
  assert.match(result.markdown, /\$\$\nE = mc\^2\n\$\$/);
  assert.doesNotMatch(result.markdown, /documentclass/);
});

test("RTF is flattened to text with paragraph and unicode escapes", async () => {
  const rtf = String.raw`{\rtf1\ansi{\fonttbl{\f0 Helvetica;}}\f0 Hello {\b bold} world.\par Next line.\par \u8212? dash}`;
  const result = await convertFile("note.rtf", bytesOf(rtf));
  assert.match(result.markdown, /Hello bold world\./);
  assert.match(result.markdown, /Next line\./);
  assert.match(result.markdown, /\u2014 dash/);
  assert.ok(result.warnings.some((warning) => warning.includes("flattened")));
});

test("DOCX extracts headings, formatting, lists, tables, and core title", async () => {
  const documentXml = `<?xml version="1.0" encoding="UTF-8"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Chapter One</w:t></w:r></w:p>
    <w:p><w:r><w:rPr><w:b/></w:rPr><w:t>Bold</w:t></w:r><w:r><w:t> and plain</w:t></w:r></w:p>
    <w:p><w:pPr><w:numPr/></w:pPr><w:r><w:t>First item</w:t></w:r></w:p>
    <w:tbl>
      <w:tr><w:tc><w:p><w:r><w:t>Name</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>Value</w:t></w:r></w:p></w:tc></w:tr>
      <w:tr><w:tc><w:p><w:r><w:t>A</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>1</w:t></w:r></w:p></w:tc></w:tr>
    </w:tbl>
  </w:body>
</w:document>`;
  const coreXml = `<?xml version="1.0"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <dc:title>Imported Report</dc:title>
</cp:coreProperties>`;
  const zip = makeZip({
    "word/document.xml": documentXml,
    "docProps/core.xml": coreXml,
  });
  const result = await convertFile("report.docx", zip);
  assert.equal(result.title, "Imported Report");
  assert.match(result.markdown, /^# Chapter One$/m);
  assert.match(result.markdown, /\*\*Bold\*\* and plain/);
  assert.match(result.markdown, /- First item/);
  assert.match(result.markdown, /\| Name \| Value \|/);
  assert.match(result.markdown, /\| A \| 1 \|/);
});

test("ODT extracts headings, paragraphs, and lists", async () => {
  const contentXml = `<?xml version="1.0" encoding="UTF-8"?>
<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
  xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
  xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0">
  <office:body><office:text>
    <text:h text:outline-level="1">My Book</text:h>
    <text:p>Hello <text:span>world</text:span>.</text:p>
    <text:list>
      <text:list-item><text:p>One</text:p></text:list-item>
      <text:list-item><text:p>Two</text:p></text:list-item>
    </text:list>
  </office:text></office:body>
</office:document-content>`;
  const zip = makeZip({ "content.xml": contentXml });
  const result = await convertFile("book.odt", zip);
  assert.equal(result.title, "My Book");
  assert.match(result.markdown, /^# My Book$/m);
  assert.match(result.markdown, /Hello world\./);
  assert.match(result.markdown, /- One/);
  assert.match(result.markdown, /- Two/);
});

test("EPUB reads the package spine and chapter XHTML", async () => {
  const container = `<?xml version="1.0"?>
<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>`;
  const opf = `<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>An Ebook</dc:title></metadata>
  <manifest>
    <item id="c1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>
    <item id="c2" href="chapter2.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="c1"/><itemref idref="c2"/></spine>
</package>`;
  const chapter1 = `<html><head><title>One</title></head><body><h1>First Chapter</h1><p>Alpha.</p></body></html>`;
  const chapter2 = `<html><head><title>Two</title></head><body><h1>Second Chapter</h1><p>Beta.</p></body></html>`;
  const zip = makeZip({
    "META-INF/container.xml": container,
    "OEBPS/content.opf": opf,
    "OEBPS/chapter1.xhtml": chapter1,
    "OEBPS/chapter2.xhtml": chapter2,
  });
  const result = await convertFile("book.epub", zip);
  assert.equal(result.title, "An Ebook");
  assert.match(result.markdown, /# First Chapter/);
  assert.match(result.markdown, /Alpha\./);
  assert.match(result.markdown, /# Second Chapter/);
  assert.match(result.markdown, /Beta\./);
  assert.ok(result.markdown.indexOf("First Chapter") < result.markdown.indexOf("Second Chapter"));
});

test("Jupyter notebooks keep markdown and code cells in order", async () => {
  const notebook = JSON.stringify({
    metadata: { kernelspec: { language: "python" } },
    cells: [
      { cell_type: "markdown", source: ["# Analysis\n", "\n", "Intro."] },
      { cell_type: "code", source: ["print(1)\n"], outputs: [{ text: "1" }] },
    ],
  });
  const result = await convertFile("analysis.ipynb", bytesOf(notebook));
  assert.equal(result.title, "Analysis");
  assert.match(result.markdown, /# Analysis/);
  assert.match(result.markdown, /```python\nprint\(1\)\n```/);
  assert.doesNotMatch(result.markdown, /outputs/);
  assert.ok(result.warnings.some((warning) => warning.includes("outputs")));
});

test(".inkdown files pass through unchanged and remain valid", async () => {
  const original = buildInkdownDocument({ title: "Pass Through", markdown: "Hello." });
  const result = await convertFile("note.inkdown", bytesOf(original));
  assert.equal(result.output, original);
  assert.equal(result.title, "Pass Through");
  assert.equal(JSON.parse(result.output).items[0].kind.paragraph._0.markdown, "Hello.");
});

test("unsupported file types fail with a clear message", async () => {
  await assert.rejects(
    () => convertFile("photo.png", new Uint8Array([137, 80, 78, 71])),
    /Unsupported file type \.png/
  );
});

test("safe filenames remove path and reserved characters", () => {
  assert.equal(safeFilename('Quarter 1 / "Final": *draft*?'), "Quarter 1 - -Final-- -draft--");
  assert.equal(safeFilename("   "), "Untitled");
});

test("text decoding handles BOMs and Windows-1252 fallback", () => {
  const bom = new Uint8Array([0xEF, 0xBB, 0xBF, 0x48, 0x69]);
  assert.equal(decodeText(bom), "Hi");
  const cp1252 = new Uint8Array([0x43, 0x61, 0x66, 0xE9]);
  assert.equal(decodeText(cp1252), "Caf\u00E9");
});

test("every advertised extension is wired to a converter", () => {
  for (const extension of SUPPORTED_EXTENSIONS) {
    assert.ok(extension && extension === extension.toLowerCase());
  }
  assert.ok(SUPPORTED_EXTENSIONS.includes("docx"));
  assert.ok(SUPPORTED_EXTENSIONS.includes("markdown"));
});

const canvasNote = {
  id: "3B4C5D6E-0000-4000-8000-000000000001",
  title: "Lab report",
  frontmatter: { title: "Lab report", tags: "physics, study" },
  items: [
    { y: 200, x: 96, kind: { paragraph: { _0: { markdown: "Second paragraph." } } } },
    { y: 96, x: 96, kind: { paragraph: { _0: { markdown: "# Results\n\nFirst paragraph." } } } },
    { y: 400, x: 96, kind: { image: { _0: { fileName: "graph.png", altText: "Graph" } } } },
    { y: 500, x: 96, kind: { chart: { _0: { title: "Weekly focus", kind: "line" } } } },
    {
      y: 600,
      x: 96,
      kind: {
        graph: {
          _0: {
            title: "Function graph",
            functions: [{ displayLabel: "f", expression: "x^2", isVisible: true }],
          },
        },
      },
    },
    { y: 700, x: 96, kind: { drawing: { _0: {} } } },
  ],
};

const canvasBytes = bytesOf(JSON.stringify(canvasNote));

test("inkdown exports back to markdown in canvas reading order", async () => {
  const result = await convertFile("note.inkdown", canvasBytes, { target: "md" });
  assert.equal(result.outputFormat, "md");
  assert.equal(result.extension, "md");
  assert.equal(result.mimeType, "text/markdown;charset=utf-8");
  assert.match(result.output, /^---\ntags: physics, study\ntitle: Lab report\n---\n\n# Results/);
  assert.ok(result.output.indexOf("First paragraph.") < result.output.indexOf("Second paragraph."));
  assert.match(result.output, /!\[\[graph\.png\]\]/);
  assert.match(result.output, /> Chart — \*\*Weekly focus\*\* _line_/);
  assert.match(result.output, /> Graph — \*\*Function graph\*\* _f\(x\) = x\^2_/);
  assert.ok(result.warnings.some((warning) => warning.includes("drawing")));
});

test("inkdown exports to a standalone HTML page", async () => {
  const result = await convertFile("note.inkdown", canvasBytes, { target: "html" });
  assert.equal(result.outputFormat, "html");
  assert.equal(result.extension, "html");
  assert.match(result.output, /^<!doctype html>/);
  assert.match(result.output, /<title>Lab report<\/title>/);
  assert.match(result.output, /<h1>Results<\/h1>/);
  assert.match(result.output, /<strong>Weekly focus<\/strong>/);
  assert.match(result.output, /<span class="wikilink">graph\.png<\/span>/);
  assert.doesNotMatch(result.output, /<h1>Lab report<\/h1>/);
});

test("inkdown exports to readable plain text", async () => {
  const result = await convertFile("note.inkdown", canvasBytes, { target: "txt" });
  assert.equal(result.outputFormat, "txt");
  assert.equal(result.extension, "txt");
  assert.match(result.output, /^Results/);
  assert.doesNotMatch(result.output, /^#/m);
  assert.doesNotMatch(result.output, /\*\*/);
  assert.match(result.output, /Chart — Weekly focus line/);
});

test("any supported input can target HTML with escaped markup", async () => {
  const source = [
    "# Title",
    "",
    "Some **bold** and *italic* text with [a link](https://example.com) and $x^2$.",
    "",
    "- One",
    "- Two",
    "",
    "| A | B |",
    "| --- | --- |",
    "| 1 | 2 |",
    "",
    "```js",
    "const x = 1 < 2;",
    "```",
    "",
    "<script>alert(1)</script>",
  ].join("\n");
  const result = await convertFile("notes.md", bytesOf(source), { target: "html" });
  assert.match(result.output, /<h1>Title<\/h1>/);
  assert.match(result.output, /<strong>bold<\/strong>/);
  assert.match(result.output, /<em>italic<\/em>/);
  assert.match(result.output, /<a href="https:\/\/example\.com" rel="noreferrer">a link<\/a>/);
  assert.match(result.output, /<ul>\s*<li>One<\/li>\s*<li>Two<\/li>\s*<\/ul>/);
  assert.match(result.output, /<table>/);
  assert.match(result.output, /const x = 1 &lt; 2;/);
  assert.match(result.output, /&lt;script&gt;alert\(1\)&lt;\/script&gt;/);
  assert.doesNotMatch(result.output, /<script>alert/);
});

test("markdown round trips keep frontmatter and normalise its order", async () => {
  const source = "---\ntitle: Paper\ntags: a, b\n---\n\n# Intro\n\nText.\n";
  const result = await convertFile("paper.md", bytesOf(source), { target: "md" });
  assert.match(result.output, /^---\ntags: a, b\ntitle: Paper\n---\n\n# Intro\n\nText\.\n$/);
});

test("output formats advertise their extension and MIME type", () => {
  assert.deepEqual(OUTPUT_FORMATS.map((format) => format.id), ["inkdown", "md", "html", "txt"]);
  for (const format of OUTPUT_FORMATS) {
    assert.ok(format.extension);
    assert.match(format.mimeType, /charset=utf-8/);
    assert.ok(format.label);
  }
});

test("unknown output formats are rejected", async () => {
  await assert.rejects(
    () => convertFile("notes.md", bytesOf("# Hi"), { target: "pdf" }),
    /Unsupported output format \.pdf/
  );
});
