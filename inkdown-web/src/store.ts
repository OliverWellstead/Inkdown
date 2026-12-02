// Local-first note library. Everything lives in localStorage; there is no
// account, network request, or server. Notes keep the macOS `.inkdown` shape.

import { wikiLinks } from "./core/markdown";
import {
  type CanvasDocument,
  type CanvasItem,
  type ChartData,
  type GraphData,
  blankDocument,
  decodeDocument,
  documentMarkdown,
  documentTags,
  encodeDocument,
  newId,
  normalizeChart,
  normalizeGraph,
  nowIso,
  setDocumentMarkdown,
  starterChart,
  starterGraph,
  suggestedTitle,
  wordCount,
} from "./core/types";

export type EditorMode = "write" | "split" | "preview";
export type ThemePreference = "system" | "light" | "dark";

export interface Settings {
  theme: ThemePreference;
  showSidebar: boolean;
  showOutline: boolean;
  proseSize: number;
  readingWidth: number;
  typewriter: boolean;
}

export interface VersionEntry {
  id: string;
  savedAt: string;
  label?: string;
  hash: string;
  document: CanvasDocument;
}

export interface NoteRecord {
  document: CanvasDocument;
  assets: Record<string, string>;
  folder: string;
  trashedAt?: string;
  originalFolder?: string;
  versions: VersionEntry[];
  autoTitle: boolean;
}

export interface SessionState {
  tabs: string[];
  activeId: string | null;
  mode: EditorMode;
}

interface LibraryData {
  version: 1;
  notes: NoteRecord[];
  folders: string[];
  session: SessionState;
  settings: Settings;
}

export interface SearchResult {
  note: NoteRecord;
  snippet: string;
  matches: number;
}

export const STORAGE_KEY = "inkdown-web-v1";

const DEFAULT_SETTINGS: Settings = {
  theme: "system",
  showSidebar: true,
  showOutline: false,
  proseSize: 17,
  readingWidth: 720,
  typewriter: false,
};

export class InkdownStore {
  notes: NoteRecord[] = [];
  folders: string[] = [];
  session: SessionState = { tabs: [], activeId: null, mode: "split" };
  settings: Settings = { ...DEFAULT_SETTINGS };
  lastError: string | null = null;

  constructor() {
    this.load();
  }

  private load(): void {
    let raw: string | null = null;
    try {
      raw = localStorage.getItem(STORAGE_KEY);
    } catch {
      this.seed();
      return;
    }
    if (!raw) {
      this.seed();
      return;
    }
    try {
      const parsed = JSON.parse(raw) as Partial<LibraryData>;
      if (!Array.isArray(parsed.notes)) throw new Error("Invalid library");
      this.notes = parsed.notes
        .map((entry) => this.normalizeRecord(entry))
        .filter((entry): entry is NoteRecord => Boolean(entry));
      this.folders = Array.isArray(parsed.folders) ? parsed.folders.filter((folder) => typeof folder === "string") : [];
      this.settings = { ...DEFAULT_SETTINGS, ...(parsed.settings ?? {}) };
      this.session = {
        tabs: Array.isArray(parsed.session?.tabs) ? parsed.session.tabs : [],
        activeId: typeof parsed.session?.activeId === "string" ? parsed.session.activeId : null,
        mode: ["write", "split", "preview"].includes(String(parsed.session?.mode))
          ? (parsed.session?.mode as EditorMode)
          : "split",
      };
      if (!this.notes.length) this.seed();
      this.reconcileSession();
    } catch (error) {
      this.lastError = `The library could not be read (${String(error)}). A new library was started.`;
      this.seed();
    }
  }

  private normalizeRecord(entry: unknown): NoteRecord | null {
    if (!entry || typeof entry !== "object") return null;
    const record = entry as Record<string, unknown>;
    const document = decodeDocument(record.document);
    if (!document) return null;
    const assets: Record<string, string> = {};
    if (record.assets && typeof record.assets === "object") {
      for (const [name, value] of Object.entries(record.assets as Record<string, unknown>)) {
        if (typeof value === "string") assets[name] = value;
      }
    }
    const versions: VersionEntry[] = Array.isArray(record.versions)
      ? record.versions
          .map((version) => {
            if (!version || typeof version !== "object") return null;
            const versionRecord = version as Record<string, unknown>;
            const snapshot = decodeDocument(versionRecord.document);
            if (!snapshot) return null;
            return {
              id: String(versionRecord.id ?? newId()),
              savedAt: String(versionRecord.savedAt ?? nowIso()),
              ...(typeof versionRecord.label === "string" ? { label: versionRecord.label } : {}),
              hash: String(versionRecord.hash ?? hashDocument(snapshot)),
              document: snapshot,
            };
          })
          .filter((version): version is VersionEntry => Boolean(version))
      : [];
    return {
      document,
      assets,
      folder: typeof record.folder === "string" ? record.folder : "",
      ...(typeof record.trashedAt === "string" ? { trashedAt: record.trashedAt } : {}),
      ...(typeof record.originalFolder === "string" ? { originalFolder: record.originalFolder } : {}),
      versions,
      autoTitle: record.autoTitle !== false,
    };
  }

  private seed(): void {
    const welcome = makeWelcomeNote();
    this.notes = [welcome];
    this.folders = [];
    this.session = { tabs: [welcome.document.id], activeId: welcome.document.id, mode: "split" };
    this.persist();
  }

  persist(): void {
    this.lastError = null;
    try {
      const data: LibraryData = {
        version: 1,
        notes: this.notes,
        folders: this.folders,
        session: this.session,
        settings: this.settings,
      };
      localStorage.setItem(STORAGE_KEY, JSON.stringify(data));
    } catch (error) {
      this.lastError =
        error instanceof DOMException && error.name === "QuotaExceededError"
          ? "Browser storage is full. Delete a note or remove a pasted image, then save again."
          : `Could not save to browser storage: ${String(error)}`;
    }
  }

  // MARK: - Queries

  activeNotes(): NoteRecord[] {
    return this.notes.filter((note) => !note.trashedAt);
  }

  trashedNotes(): NoteRecord[] {
    return this.notes.filter((note) => note.trashedAt);
  }

  get(id: string | null): NoteRecord | undefined {
    if (!id) return undefined;
    return this.notes.find((note) => note.document.id === id);
  }

  noteByTitle(title: string): NoteRecord | undefined {
    const normalized = title.trim().toLowerCase();
    if (!normalized) return undefined;
    return this.activeNotes().find(
      (note) => note.document.title.trim().toLowerCase() === normalized,
    );
  }

  noteByWikiTarget(target: string): NoteRecord | undefined {
    const [path] = target.split("#");
    const cleaned = path.trim().replace(/^\/|\/$/g, "");
    if (!cleaned) return undefined;
    if (cleaned.includes("/")) {
      const folder = cleaned.slice(0, cleaned.lastIndexOf("/"));
      const title = cleaned.slice(cleaned.lastIndexOf("/") + 1);
      const match = this.activeNotes().find(
        (note) =>
          note.folder.toLowerCase() === folder.toLowerCase() &&
          note.document.title.toLowerCase() === title.toLowerCase(),
      );
      if (match) return match;
    }
    return this.noteByTitle(cleaned);
  }

  tags(): { tag: string; count: number }[] {
    const counts = new Map<string, number>();
    for (const note of this.activeNotes()) {
      for (const tag of documentTags(note.document)) {
        counts.set(tag, (counts.get(tag) ?? 0) + 1);
      }
    }
    return [...counts.entries()]
      .map(([tag, count]) => ({ tag, count }))
      .sort((a, b) => a.tag.localeCompare(b.tag));
  }

  allFolders(): string[] {
    const folders = new Set(this.folders);
    for (const note of this.activeNotes()) {
      if (note.folder) {
        const parts = note.folder.split("/");
        for (let index = 1; index <= parts.length; index += 1) {
          folders.add(parts.slice(0, index).join("/"));
        }
      }
    }
    return [...folders].sort((a, b) => a.localeCompare(b));
  }

  folderNotes(folder: string): NoteRecord[] {
    return this.activeNotes().filter(
      (note) => note.folder === folder || note.folder.startsWith(`${folder}/`),
    );
  }

  backlinks(noteId: string): NoteRecord[] {
    const note = this.get(noteId);
    if (!note) return [];
    const target = note.document.title.trim().toLowerCase();
    if (!target) return [];
    return this.activeNotes().filter((candidate) => {
      if (candidate.document.id === noteId) return false;
      const body = documentMarkdown(candidate.document);
      return wikiLinks(body).some((link) => {
        const [path] = link.split("#");
        const clean = path.trim().toLowerCase();
        return (
          clean === target ||
          clean === `${candidate.folder}/${target}`.toLowerCase() ||
          clean.split("/").pop() === target
        );
      });
    });
  }

  wordCount(note: NoteRecord): number {
    return wordCount(note.document);
  }

  search(query: string): SearchResult[] {
    const normalized = query.trim().toLowerCase();
    if (!normalized) return [];
    const results: SearchResult[] = [];
    for (const note of this.activeNotes()) {
      const body = documentMarkdown(note.document);
      const title = note.document.title;
      const tags = documentTags(note.document).join(" ");
      const haystack = `${title}\n${body}\n${tags}\n${note.folder}`.toLowerCase();
      const matches = countOccurrences(haystack, normalized);
      if (!matches) continue;
      const index = body.toLowerCase().indexOf(normalized);
      const snippetStart = Math.max(0, index - 40);
      const snippet = index >= 0 ? body.slice(snippetStart, index + normalized.length + 90) : body.slice(0, 120);
      results.push({
        note,
        matches,
        snippet: `${snippetStart > 0 ? "…" : ""}${snippet.replace(/\s+/g, " ")}${snippet.length >= 120 ? "…" : ""}`,
      });
    }
    return results.sort((a, b) => b.matches - a.matches);
  }

  // MARK: - Notes

  createNote(options: { title?: string; body?: string; folder?: string } = {}): NoteRecord {
    const document = blankDocument(options.title?.trim() || "Untitled");
    if (options.body) setDocumentMarkdown(document, options.body);
    const note: NoteRecord = {
      document,
      assets: {},
      folder: options.folder ?? "",
      versions: [],
      autoTitle: !options.title,
    };
    this.notes.unshift(note);
    this.persist();
    return note;
  }

  open(noteId: string): NoteRecord | undefined {
    const note = this.get(noteId);
    if (!note || note.trashedAt) return undefined;
    this.session.activeId = noteId;
    if (!this.session.tabs.includes(noteId)) this.session.tabs.push(noteId);
    note.document.lastOpenedAt = nowIso();
    this.persist();
    return note;
  }

  closeTab(noteId: string): void {
    this.session.tabs = this.session.tabs.filter((id) => id !== noteId);
    if (this.session.activeId === noteId) {
      this.session.activeId = this.session.tabs[this.session.tabs.length - 1] ?? null;
    }
    this.persist();
  }

  updateBody(
    noteId: string,
    markdown: string,
    options: { version?: boolean; persist?: boolean } = {},
  ): void {
    const note = this.get(noteId);
    if (!note) return;
    setDocumentMarkdown(note.document, markdown);
    note.document.updatedAt = nowIso();
    if (note.autoTitle) {
      const title = suggestedTitle(note.document);
      if (title) note.document.title = title;
    }
    if (options.version) this.recordVersion(note);
    if (options.persist !== false) this.persist();
  }

  updateTitle(noteId: string, title: string, manual = true, persist = true): void {
    const note = this.get(noteId);
    if (!note) return;
    const clean = title.trim() || "Untitled";
    if (clean === note.document.title) return;
    note.document.title = clean;
    note.document.updatedAt = nowIso();
    if (manual) note.autoTitle = false;
    if (persist) this.persist();
  }

  setFavorite(noteId: string, favorite: boolean): void {
    const note = this.get(noteId);
    if (!note) return;
    note.document.isFavorite = favorite || undefined;
    this.persist();
  }

  setPinned(noteId: string, pinned: boolean): void {
    const note = this.get(noteId);
    if (!note) return;
    note.document.isPinned = pinned || undefined;
    this.persist();
  }

  moveToFolder(noteId: string, folder: string): void {
    const note = this.get(noteId);
    if (!note) return;
    note.folder = cleanFolder(folder);
    this.persist();
  }

  trash(noteId: string): void {
    const note = this.get(noteId);
    if (!note || note.trashedAt) return;
    note.trashedAt = nowIso();
    note.originalFolder = note.folder;
    this.session.tabs = this.session.tabs.filter((id) => id !== noteId);
    if (this.session.activeId === noteId) {
      this.session.activeId = this.session.tabs[this.session.tabs.length - 1] ?? null;
    }
    this.persist();
  }

  restore(noteId: string): void {
    const note = this.get(noteId);
    if (!note || !note.trashedAt) return;
    delete note.trashedAt;
    note.folder = note.originalFolder ?? "";
    delete note.originalFolder;
    this.persist();
  }

  deleteForever(noteId: string): void {
    this.notes = this.notes.filter((note) => note.document.id !== noteId);
    this.session.tabs = this.session.tabs.filter((id) => id !== noteId);
    if (this.session.activeId === noteId) {
      this.session.activeId = this.session.tabs[this.session.tabs.length - 1] ?? null;
    }
    this.persist();
  }

  duplicate(noteId: string): NoteRecord | undefined {
    const note = this.get(noteId);
    if (!note) return undefined;
    const copy = cloneDocument(note.document);
    copy.id = newId();
    copy.title = `${copy.title} copy`;
    copy.createdAt = nowIso();
    copy.updatedAt = nowIso();
    copy.isPinned = undefined;
    copy.items = copy.items.map((item) => ({ ...item, id: newId() }));
    const record: NoteRecord = {
      document: copy,
      assets: { ...note.assets },
      folder: note.folder,
      versions: [],
      autoTitle: false,
    };
    this.notes.unshift(record);
    this.persist();
    return record;
  }

  // MARK: - Items

  addItem(noteId: string, item: CanvasItem): void {
    const note = this.get(noteId);
    if (!note) return;
    note.document.items.push(item);
    note.document.updatedAt = nowIso();
    this.persist();
  }

  updateItem(noteId: string, itemId: string, update: (item: CanvasItem) => void): void {
    const note = this.get(noteId);
    if (!note) return;
    const item = note.document.items.find((entry) => entry.id === itemId);
    if (!item) return;
    update(item);
    note.document.updatedAt = nowIso();
    this.persist();
  }

  removeItem(noteId: string, itemId: string): void {
    const note = this.get(noteId);
    if (!note) return;
    note.document.items = note.document.items.filter((item) => item.id !== itemId);
    note.document.updatedAt = nowIso();
    this.persist();
  }

  // MARK: - Assets

  addAsset(noteId: string, fileName: string, dataUrl: string): string | null {
    const note = this.get(noteId);
    if (!note) return null;
    const clean = fileName.replace(/[^\w.\-]+/g, "-").replace(/^-+|-+$/g, "") || "image";
    let name = clean;
    let counter = 2;
    while (note.assets[name]) {
      const dot = clean.lastIndexOf(".");
      name = dot > 0 ? `${clean.slice(0, dot)}-${counter}${clean.slice(dot)}` : `${clean}-${counter}`;
      counter += 1;
    }
    note.assets[name] = dataUrl;
    this.persist();
    if (this.lastError) {
      delete note.assets[name];
      return null;
    }
    return name;
  }

  assetUrl(noteId: string, name: string): string | undefined {
    return this.get(noteId)?.assets[name];
  }

  // MARK: - Versions

  recordVersion(note: NoteRecord, label?: string): VersionEntry {
    const hash = hashDocument(note.document);
    const latest = note.versions[0];
    if (!label && latest && latest.hash === hash) return latest;
    const entry: VersionEntry = {
      id: newId(),
      savedAt: nowIso(),
      hash,
      ...(label ? { label } : {}),
      document: cloneDocument(note.document),
    };
    note.versions.unshift(entry);
    const labelled = note.versions.filter((version) => version.label);
    const unlabelled = note.versions.filter((version) => !version.label).slice(0, 40);
    note.versions = [...labelled, ...unlabelled].sort(
      (a, b) => Date.parse(b.savedAt) - Date.parse(a.savedAt),
    );
    return entry;
  }

  saveVersion(noteId: string, label?: string): void {
    const note = this.get(noteId);
    if (!note) return;
    this.recordVersion(note, label?.trim() || undefined);
    this.persist();
  }

  restoreVersion(noteId: string, versionId: string): void {
    const note = this.get(noteId);
    if (!note) return;
    const version = note.versions.find((entry) => entry.id === versionId);
    if (!version) return;
    this.recordVersion(note); // Preserve the pre-restore state.
    const restored = cloneDocument(version.document);
    restored.updatedAt = nowIso();
    note.document = restored;
    note.autoTitle = false;
    this.persist();
  }

  deleteVersion(noteId: string, versionId: string): void {
    const note = this.get(noteId);
    if (!note) return;
    note.versions = note.versions.filter((version) => version.id !== versionId);
    this.persist();
  }

  // MARK: - Folders

  createFolder(name: string): string | null {
    const folder = cleanFolder(name);
    if (!folder) return null;
    if (!this.folders.includes(folder)) this.folders.push(folder);
    this.folders.sort((a, b) => a.localeCompare(b));
    this.persist();
    return folder;
  }

  renameFolder(oldName: string, newName: string): void {
    const clean = cleanFolder(newName);
    if (!clean) return;
    this.folders = this.folders.map((folder) =>
      folder === oldName ? clean : folder.startsWith(`${oldName}/`) ? `${clean}${folder.slice(oldName.length)}` : folder,
    );
    for (const note of this.notes) {
      if (note.folder === oldName) note.folder = clean;
      else if (note.folder.startsWith(`${oldName}/`)) note.folder = `${clean}${note.folder.slice(oldName.length)}`;
    }
    this.persist();
  }

  deleteFolder(folder: string): void {
    this.folders = this.folders.filter((entry) => entry !== folder && !entry.startsWith(`${folder}/`));
    for (const note of this.notes) {
      if (note.folder === folder || note.folder.startsWith(`${folder}/`)) note.folder = "";
    }
    this.persist();
  }

  // MARK: - Import and export

  importInkdown(text: string, name: string): NoteRecord | null {
    const document = decodeDocument(text);
    if (!document) return null;
    const assets: Record<string, string> = {};
    try {
      const parsed = JSON.parse(text) as { assets?: Record<string, unknown> };
      if (parsed.assets && typeof parsed.assets === "object") {
        for (const [key, value] of Object.entries(parsed.assets)) {
          if (typeof value === "string") assets[key] = value;
        }
      }
    } catch {
      // decodeDocument already validated the document; assets are optional.
    }
    const note: NoteRecord = {
      document,
      assets,
      folder: "",
      versions: [],
      autoTitle: false,
    };
    this.notes.unshift(note);
    this.persist();
    void name;
    return note;
  }

  importMarkdown(text: string, name: string): NoteRecord {
    const titleFromFile = name.replace(/\.(md|markdown|txt)$/i, "").trim();
    const document = blankDocument(titleFromFile || "Imported note");
    setDocumentMarkdown(document, text);
    const note: NoteRecord = {
      document,
      assets: {},
      folder: "",
      versions: [],
      autoTitle: true,
    };
    const candidate = suggestedTitle(document);
    if (candidate) note.document.title = candidate;
    this.notes.unshift(note);
    this.persist();
    return note;
  }

  exportInkdown(note: NoteRecord): string {
    return encodeDocument(note.document);
  }

  // MARK: - Session and settings

  setSession(session: Partial<SessionState>): void {
    this.session = { ...this.session, ...session };
    this.persist();
  }

  updateSettings(settings: Partial<Settings>): void {
    this.settings = { ...this.settings, ...settings };
    this.persist();
  }

  private reconcileSession(): void {
    const available = new Set(this.activeNotes().map((note) => note.document.id));
    this.session.tabs = this.session.tabs.filter((id) => available.has(id));
    if (this.session.activeId && !available.has(this.session.activeId)) {
      this.session.activeId = this.session.tabs[0] ?? this.activeNotes()[0]?.document.id ?? null;
    }
    if (!this.session.activeId && this.activeNotes().length) {
      this.session.activeId = this.activeNotes()[0].document.id;
    }
    if (this.session.activeId && !this.session.tabs.length) this.session.tabs = [this.session.activeId];
  }
}

// MARK: - Helpers

export function cloneDocument(document: CanvasDocument): CanvasDocument {
  return JSON.parse(JSON.stringify(document)) as CanvasDocument;
}

export function hashDocument(document: CanvasDocument): string {
  const text = encodeDocument(document);
  let hash = 0x811c9dc5;
  for (let index = 0; index < text.length; index += 1) {
    hash ^= text.charCodeAt(index);
    hash = Math.imul(hash, 0x01000193);
  }
  return (hash >>> 0).toString(16).padStart(8, "0");
}

function countOccurrences(haystack: string, needle: string): number {
  let count = 0;
  let index = 0;
  for (;;) {
    const found = haystack.indexOf(needle, index);
    if (found === -1) break;
    count += 1;
    index = found + needle.length;
  }
  return count;
}

function cleanFolder(name: string): string {
  return name
    .split("/")
    .map((part) => part.trim().replace(/[\\:*?"<>|]/g, ""))
    .filter(Boolean)
    .join("/");
}

// MARK: - Welcome note

export function makeWelcomeNote(): NoteRecord {
  const document = blankDocument("Welcome to Inkdown");
  document.isFavorite = true;
  const body = `# Welcome to Inkdown

Inkdown is a **local-first notebook** for Markdown, mathematics, charts, and hand-drawn ink. Everything you type stays in this browser until you export it. Notes use the same \`.inkdown\` JSON as the Mac app, so they move between editions without conversion.

This page is a live example. Edit it, or press **New note** in the sidebar and start writing.

> [!tip] Your notes, your files
> There is no account and no sync service. Use **Export** in the toolbar to download the note as Markdown, standalone HTML, \`.inkdown\` JSON, or plain text.

## Write, split, preview

The toolbar switches between **Write**, **Split**, and **Preview**. Markdown typesets in place: headings, lists, tables, callouts, code, footnotes, and LaTeX math. Raw HTML is sanitised; Mermaid diagrams render in strict mode.

Inline math such as $e^{i\\pi} + 1 = 0$ sits in the sentence. Display math gets its own block:

$$
\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
$$

## Mathematics you can touch

The function graph below is live mathematics, not a picture. Drag the **a** slider under the plot to change the parabola. The graph is saved with the note as functions and a view window.

## Charts

The chart beside it is built from labelled values. Open **Edit** on either card to change the data, the chart type, or the functions.

## Tasks and tables

- [x] Open the welcome note
- [ ] Write a first paragraph
- [ ] Add a chart with **Edit**
- [ ] Export the note as HTML

| Feature | Web edition | Mac app |
| --- | --- | --- |
| Markdown and LaTeX | Yes | Yes |
| Charts and live graphs | Yes | Yes |
| Ink | Shown | Drawn |
| Local files | Browser storage | \`.inkdown\` folder |

## Code and diagrams

\`\`\`ts
type Note = {
  title: string;
  body: string;
};
\`\`\`

\`\`\`mermaid
flowchart LR
  Write --> Preview
  Preview --> Export
  Export --> Files
\`\`\`

## Links and tags

Link between notes with wiki links such as [[Welcome to Inkdown]] or a heading like [[Welcome to Inkdown#Charts]]. Tags anywhere become filters: #welcome #math #web.

> [!note] About this edition
> The web edition ports the Mac core model, Markdown grammar, chart types, and function plotter. The freeform ink canvas, PDF export, and filesystem folders remain macOS-specific; here, folders and the note graph live in the sidebar.

---

*Press \`⌘K\` (or \`Ctrl+K\`) for the command palette, and \`⌘S\` to keep a named version.*`;
  setDocumentMarkdown(document, body);

  const chart = starterChart("line");
  chart.title = "A week of focus";
  document.items.push({
    id: newId(),
    x: 96,
    y: 1100,
    width: 602,
    height: 340,
    kind: { type: "chart", data: chart },
  });

  const graph = starterGraph();
  graph.title = "A family of parabolas";
  graph.functions = [
    {
      id: newId(),
      label: "f",
      expression: "a x^2",
      colorHex: "#2F6B4F",
      isVisible: true,
      showsDerivative: false,
    },
  ];
  graph.parameters = [
    { id: newId(), name: "a", value: 1, minimum: -2, maximum: 2, step: 0.1 },
  ];
  graph.viewport = { xMin: -4, xMax: 4, yMin: -5, yMax: 7 };
  document.items.push({
    id: newId(),
    x: 96,
    y: 1480,
    width: 602,
    height: 380,
    kind: { type: "graph", data: graph },
  });

  const highlightPoints: { x: number; y: number }[] = [];
  for (let step = 0; step <= 36; step += 1) {
    const t = step / 36;
    highlightPoints.push({ x: 100 + t * 248, y: 132 + Math.sin(t * Math.PI * 2) * 2.4 });
  }
  document.items.push({
    id: newId(),
    x: 90,
    y: 122,
    width: 280,
    height: 24,
    kind: {
      type: "drawing",
      data: {
        tool: "highlighter",
        points: highlightPoints,
        start: { x: 0, y: 0 },
        end: { x: 0, y: 0 },
        colorHex: "#C7B36A",
        lineWidth: 18,
        filled: false,
      },
    },
  });

  return {
    document,
    assets: {},
    folder: "",
    versions: [],
    autoTitle: false,
  };
}

export function noteTitle(note: NoteRecord): string {
  return note.document.title.trim() || "Untitled";
}

export function notePreview(note: NoteRecord): string {
  const body = documentMarkdown(note.document)
    .replace(/```[\s\S]*?```/g, " ")
    .replace(/[#>*_`~[\]()!-]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  return body.slice(0, 140);
}

export function noteChartCount(note: NoteRecord): number {
  return note.document.items.filter((item) => item.kind.type === "chart").length;
}

export function noteGraphCount(note: NoteRecord): number {
  return note.document.items.filter((item) => item.kind.type === "graph").length;
}

export function chartItem(chart: ChartData): CanvasItem {
  return {
    id: newId(),
    x: 96,
    y: 200,
    width: 602,
    height: 340,
    kind: { type: "chart", data: normalizeChart(chart) },
  };
}

export function graphItem(graph: GraphData): CanvasItem {
  return {
    id: newId(),
    x: 96,
    y: 200,
    width: 602,
    height: 380,
    kind: { type: "graph", data: normalizeGraph(graph) },
  };
}

export { DEFAULT_SETTINGS };
