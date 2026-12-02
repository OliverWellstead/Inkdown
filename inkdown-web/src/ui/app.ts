import { renderDocumentHTML, hydratePreview } from "../core/render";
import { headings, togglingTask } from "../core/markdown";
import { graphSVG } from "../core/graph";
import { EXPORT_FORMATS, downloadFile, exportNote, safeFilename } from "../core/export";
import { documentMarkdown, documentTags, starterChart, starterGraph } from "../core/types";
import {
  type EditorMode,
  type NoteRecord,
  InkdownStore,
  chartItem,
  graphItem,
  notePreview,
  noteTitle,
} from "../store";
import type { Command, DialogHost, Filter, ToastKind } from "./types";
import { escapeHtml, formatRelativeDate, isEditableTarget } from "./dom";
import { icon } from "./icons";
import {
  openChartEditor,
  openCommandPalette,
  openConfirm,
  openFolderMenu,
  openGraphEditor,
  openNoteGraph,
  openPrompt,
  openSearchDialog,
  openSettingsDialog,
  openVersionHistory,
} from "./dialogs";

interface GraphDrag {
  noteId: string;
  itemId: string;
  startX: number;
  startY: number;
  viewport: { xMin: number; xMax: number; yMin: number; yMax: number };
  width: number;
  height: number;
}

export class InkdownApp implements DialogHost {
  store = new InkdownStore();
  private root: HTMLElement;
  private activeId: string | null = null;
  private mode: EditorMode = "split";
  private filter: Filter = { kind: "all" };
  private sidebarQuery = "";
  private outlineOpen = false;
  private findOpen = false;
  private findQuery = "";
  private findReplacement = "";
  private findMatches: number[] = [];
  private findIndex = 0;
  private saveState: "saved" | "saving" | "error" = "saved";
  private previewTimer: ReturnType<typeof setTimeout> | undefined;
  private saveTimer: ReturnType<typeof setTimeout> | undefined;
  private toastTimer: ReturnType<typeof setTimeout> | undefined;
  private graphDrag: GraphDrag | null = null;
  private pendingFocus = false;
  private pendingHeading: string | null = null;

  constructor(root: HTMLElement) {
    this.root = root;
    this.activeId = this.store.session.activeId;
    this.mode = this.store.session.mode;
    this.outlineOpen = this.store.settings.showOutline;
    if (!this.store.get(this.activeId)) {
      this.activeId = this.store.activeNotes()[0]?.document.id ?? null;
    }
    if (this.activeId) this.store.open(this.activeId);
    this.applyTheme();
    this.applyTypography();
    this.render();
    this.attachEvents();
    if (this.store.lastError) this.notify(this.store.lastError, "error");
  }

  // MARK: - DialogHost

  activeNoteId(): string | null {
    return this.activeId;
  }

  refresh(): void {
    this.applyTheme();
    this.applyTypography();
    this.render();
  }

  openNote(id: string): void {
    const note = this.store.open(id);
    if (!note) return;
    const visible = this.filteredNotes().some((entry) => entry.document.id === id);
    this.activeId = id;
    if (!visible) {
      this.filter = { kind: "all" };
      this.sidebarQuery = "";
    }
    this.mode = this.store.session.mode;
    this.render();
  }

  notify(message: string, kind: ToastKind = "info"): void {
    const toast = document.getElementById("toast");
    if (!toast) return;
    toast.textContent = message;
    toast.className = `toast is-visible toast-${kind}`;
    if (this.toastTimer) clearTimeout(this.toastTimer);
    this.toastTimer = setTimeout(() => {
      toast.className = "toast";
    }, 3400);
  }

  setFilter(filter: Filter): void {
    this.filter = filter;
    this.render();
  }

  openPalette(): void {
    openCommandPalette(this, this.commands());
  }

  openSearch(): void {
    openSearchDialog(this);
  }

  openGraph(): void {
    openNoteGraph(this);
  }

  openSettings(): void {
    openSettingsDialog(this);
  }

  openVersions(noteId: string): void {
    openVersionHistory(this, noteId);
  }

  insertChart(): void {
    this.addChartBlock();
  }

  insertGraph(): void {
    this.addGraphBlock();
  }

  insertImage(): void {
    this.pickImage();
  }

  // MARK: - Theme and typography

  private applyTheme(): void {
    const preference = this.store.settings.theme;
    const dark =
      preference === "dark" ||
      (preference === "system" && window.matchMedia("(prefers-color-scheme: dark)").matches);
    document.documentElement.dataset.theme = dark ? "dark" : "light";
    document.documentElement.style.colorScheme = dark ? "dark" : "light";
  }

  private applyTypography(): void {
    document.documentElement.style.setProperty("--prose-size", `${this.store.settings.proseSize}px`);
    document.documentElement.style.setProperty("--reading-width", `${this.store.settings.readingWidth}px`);
  }

  // MARK: - Rendering

  private render(): void {
    const note = this.store.get(this.activeId);
    if (!note && this.store.activeNotes().length) {
      this.activeId = this.store.activeNotes()[0].document.id;
    }
    const active = this.store.get(this.activeId);
    document.title = active ? `${active.document.title} — Inkdown` : "Inkdown";
    this.root.innerHTML = `<div class="app-shell${this.store.settings.showSidebar ? "" : " sidebar-hidden"}">
      ${this.store.settings.showSidebar ? this.renderSidebar(active ?? null) : ""}
      <main class="main" id="main">
        ${active ? this.renderTabs() : ""}
        ${active ? this.renderNote(active) : this.renderEmpty()}
      </main>
      <div id="toast" class="toast" role="status" aria-live="polite"></div>
    </div>`;
    this.afterRender(active ?? null);
  }

  private renderSidebar(_active: NoteRecord | null): string {
    const notes = this.filteredNotes();
    const all = this.store.activeNotes();
    const favorites = all.filter((note) => note.document.isFavorite === true);
    const trashed = this.store.trashedNotes();
    const tags = this.store.tags();
    const folders = this.store.allFolders();

    const navItem = (kind: Filter["kind"], label: string, count: number, iconName: string) => `
      <button class="nav-row${this.filter.kind === kind ? " is-active" : ""}" data-action="filter" data-filter="${kind}">
        ${icon(iconName, 16)}<span>${escapeHtml(label)}</span><span class="nav-count">${count}</span>
      </button>`;

    return `<aside class="sidebar" aria-label="Note library">
      <div class="sidebar-head">
        <button class="brand" data-action="filter" data-filter="all" aria-label="All notes">
          <span class="brand-mark">I</span>
          <span class="brand-word">Inkdown</span>
          <span class="brand-edition">web</span>
        </button>
        <button class="icon-button" data-action="toggle-sidebar" title="Hide sidebar" aria-label="Hide sidebar">${icon("panel", 15)}</button>
      </div>
      <div class="new-note-row">
        <button class="new-note" data-action="new-note">${icon("plus", 16)}<span>New note</span></button>
        <button class="icon-button" data-action="import" title="Import .inkdown or Markdown" aria-label="Import">${icon("download", 16)}</button>
      </div>
      <label class="search-field">
        ${icon("search", 15)}
        <input id="sidebar-search" type="search" placeholder="Search notes" aria-label="Search notes" value="${escapeHtml(this.sidebarQuery)}" autocomplete="off">
      </label>
      <nav class="sidebar-nav" aria-label="Library">
        ${navItem("all", "All notes", all.length, "note")}
        ${navItem("favorites", "Favorites", favorites.length, "star")}
        <button class="nav-row${this.filter.kind === "trash" ? " is-active" : ""}" data-action="filter" data-filter="trash">
          ${icon("trash", 16)}<span>Trash</span><span class="nav-count">${trashed.length}</span>
        </button>
        <button class="nav-row" data-action="graph">${icon("graph", 16)}<span>Note graph</span></button>
        <button class="nav-row" data-action="search-all">${icon("search", 16)}<span>Find &amp; replace</span></button>
      </nav>

      <section class="sidebar-section">
        <div class="section-head"><span>Folders</span><button class="mini-button" data-action="add-folder" title="New folder" aria-label="New folder">${icon("plus", 13)}</button></div>
        <div class="folder-list">
          ${folders.length ? folders.map((folder) => {
            const count = this.store.folderNotes(folder).length;
            return `<div class="folder-line">
              <button class="folder-row${this.filter.kind === "folder" && this.filter.value === folder ? " is-active" : ""}" data-action="filter" data-filter="folder" data-value="${escapeHtml(folder)}">
                ${icon("folder", 14)}<span class="folder-name">${escapeHtml(folder.split("/").pop() ?? folder)}</span><span class="nav-count">${count}</span>
              </button>
              <button class="folder-more" data-action="folder-menu" data-value="${escapeHtml(folder)}" aria-label="Folder actions">${icon("more", 13)}</button>
            </div>`;
          }).join("") : `<p class="sidebar-empty">No folders yet.</p>`}
        </div>
      </section>

      ${tags.length ? `<section class="sidebar-section">
        <div class="section-head"><span>Tags</span></div>
        <div class="tag-cloud">
          ${tags.slice(0, 12).map(({ tag, count }) => `<button class="tag-chip${this.filter.kind === "tag" && this.filter.value === tag ? " is-active" : ""}" data-action="filter" data-filter="tag" data-value="${escapeHtml(tag)}">#${escapeHtml(tag)}<span>${count}</span></button>`).join("")}
        </div>
      </section>` : ""}

      <div class="note-list-head">
        <span>${this.filterLabel()}</span>
        <span class="note-list-count">${notes.length}</span>
      </div>
      <div class="note-list" id="note-list">${this.renderNoteList()}</div>

      <div class="sidebar-foot">
        <button class="foot-button" data-action="settings">${icon("settings", 15)}<span>Settings</span></button>
        <span class="storage-note">Local only</span>
      </div>
    </aside>`;
  }

  private renderNoteList(): string {
    const notes = this.filteredNotes();
    if (!notes.length) {
      return `<div class="note-list-empty">${this.sidebarQuery ? "No notes match this search." : this.filter.kind === "trash" ? "Trash is empty." : "No notes here yet."}</div>`;
    }
    return notes.map((note) => {
      const favorite = note.document.isFavorite === true;
      const pinned = note.document.isPinned === true;
      const tags = documentTags(note.document).slice(0, 2);
      if (note.trashedAt) {
        return `<article class="note-row is-trashed">
          <div class="note-row-body">
            <div class="note-row-title">${escapeHtml(noteTitle(note))}</div>
            <div class="note-snippet">${escapeHtml(notePreview(note) || "Empty note")}</div>
            <div class="trash-actions">
              <button class="text-button" data-action="restore-note" data-note-id="${escapeHtml(note.document.id)}">Restore</button>
              <button class="text-button danger" data-action="delete-forever" data-note-id="${escapeHtml(note.document.id)}">Delete forever</button>
            </div>
          </div>
        </article>`;
      }
      return `<article class="note-row${note.document.id === this.activeId ? " is-active" : ""}${pinned ? " is-pinned" : ""}" data-note-id="${escapeHtml(note.document.id)}">
        <button class="note-row-open" data-action="open-note" data-note-id="${escapeHtml(note.document.id)}" aria-label="Open ${escapeHtml(noteTitle(note))}">
          <div class="note-row-title">${pinned ? icon("pin", 11, "pin-mark") : ""}${escapeHtml(noteTitle(note))}</div>
          <div class="note-snippet">${escapeHtml(notePreview(note) || "Empty note")}</div>
          <div class="note-row-meta">
            <span>${escapeHtml(formatRelativeDate(note.document.updatedAt))}</span>
            <span>${this.store.wordCount(note)} words</span>
            ${tags.map((tag) => `<span class="mini-tag">#${escapeHtml(tag)}</span>`).join("")}
          </div>
        </button>
        <button class="note-star${favorite ? " is-on" : ""}" data-action="favorite" data-note-id="${escapeHtml(note.document.id)}" aria-label="${favorite ? "Remove from favorites" : "Add to favorites"}" title="${favorite ? "Unfavorite" : "Favorite"}">${icon("star", 14)}</button>
      </article>`;
    }).join("");
  }

  private renderTabs(): string {
    const tabs = this.store.session.tabs
      .map((id) => this.store.get(id))
      .filter((note): note is NoteRecord => Boolean(note) && !note?.trashedAt);
    return `<div class="tabbar" id="tabbar">
      <div class="tab-list" role="tablist" aria-label="Open notes">
        ${tabs.map((note) => `<div class="tab${note.document.id === this.activeId ? " is-active" : ""}" role="presentation">
          <button class="tab-label" role="tab" aria-selected="${note.document.id === this.activeId}" data-action="open-note" data-note-id="${escapeHtml(note.document.id)}" title="${escapeHtml(noteTitle(note))}">
            ${icon("note", 13)}<span>${escapeHtml(noteTitle(note))}</span>
          </button>
          <button class="tab-close" data-action="close-tab" data-note-id="${escapeHtml(note.document.id)}" aria-label="Close ${escapeHtml(noteTitle(note))}">${icon("close", 12)}</button>
        </div>`).join("")}
      </div>
      <button class="tab-new" data-action="new-note" title="New note (⌘N)" aria-label="New note">${icon("plus", 14)}</button>
    </div>`;
  }

  private renderNote(note: NoteRecord): string {
    const body = documentMarkdown(note.document);
    const tags = documentTags(note.document);
    const words = this.store.wordCount(note);
    const favorite = note.document.isFavorite === true;
    const pinned = note.document.isPinned === true;
    const outline = headings(body);
    const backlinks = this.store.backlinks(note.document.id);

    const formatButton = (format: string, iconName: string, title: string) =>
      `<button class="format-button" data-action="format" data-format="${format}" title="${title}" aria-label="${title}">${icon(iconName, 15)}</button>`;

    return `<div class="note-toolbar">
      <div class="toolbar-group">
        ${this.store.settings.showSidebar ? "" : `<button class="icon-button" data-action="toggle-sidebar" title="Show sidebar" aria-label="Show sidebar">${icon("sidebar", 16)}</button>`}
        <div class="segmented" role="group" aria-label="Editor view">
          <button data-action="set-mode" data-mode="write" class="${this.mode === "write" ? "is-active" : ""}" aria-pressed="${this.mode === "write"}">Write</button>
          <button data-action="set-mode" data-mode="split" class="${this.mode === "split" ? "is-active" : ""}" aria-pressed="${this.mode === "split"}">Split</button>
          <button data-action="set-mode" data-mode="preview" class="${this.mode === "preview" ? "is-active" : ""}" aria-pressed="${this.mode === "preview"}">Preview</button>
        </div>
        <span class="toolbar-divider" aria-hidden="true"></span>
        <div class="format-bar" role="toolbar" aria-label="Formatting">
          ${formatButton("bold", "bold", "Bold (⌘B)")}
          ${formatButton("italic", "italic", "Italic (⌘I)")}
          ${formatButton("heading", "heading", "Heading")}
          ${formatButton("link", "link", "Link")}
          ${formatButton("code", "code", "Inline code")}
          ${formatButton("quote", "quote", "Quote")}
          ${formatButton("list", "list", "Bullet list")}
          ${formatButton("task", "check", "Task")}
          ${formatButton("table", "table", "Table")}
          ${formatButton("math", "math", "Inline math (⌘M)")}
          <span class="format-divider" aria-hidden="true"></span>
          <button class="format-button" data-action="insert-chart" title="Insert chart" aria-label="Insert chart">${icon("chart", 15)}</button>
          <button class="format-button" data-action="insert-graph" title="Insert function graph" aria-label="Insert function graph">${icon("function", 15)}</button>
          <button class="format-button" data-action="insert-image" title="Insert image" aria-label="Insert image">${icon("image", 15)}</button>
        </div>
      </div>
      <div class="toolbar-group toolbar-right">
        <button class="icon-button" data-action="find-open" title="Find in note (⌘F)" aria-label="Find in note">${icon("search", 16)}</button>
        <button class="icon-button${this.outlineOpen ? " is-active" : ""}" data-action="toggle-outline" title="Outline and links" aria-label="Outline and links">${icon("outline", 16)}</button>
        <details class="menu" id="export-menu">
          <summary class="tool-button">${icon("download", 15)}<span>Export</span>${icon("chevronDown", 12)}</summary>
          <div class="menu-panel" role="menu">
            ${EXPORT_FORMATS.map((format) => `<button role="menuitem" data-action="export" data-format="${format.id}">${escapeHtml(format.label)}</button>`).join("")}
          </div>
        </details>
        <details class="menu">
          <summary class="icon-button" aria-label="More actions" title="More actions">${icon("more", 16)}</summary>
          <div class="menu-panel" role="menu">
            <button role="menuitem" data-action="save-version">${icon("history", 14)} Save version…</button>
            <button role="menuitem" data-action="versions">${icon("history", 14)} Version history</button>
            <button role="menuitem" data-action="duplicate">${icon("note", 14)} Duplicate note</button>
            <button role="menuitem" data-action="copy-markdown">${icon("code", 14)} Copy Markdown</button>
            <div class="menu-separator"></div>
            <button role="menuitem" class="danger" data-action="trash-note">${icon("trash", 14)} Move to trash</button>
          </div>
        </details>
      </div>
    </div>
    <header class="note-head">
      <div class="title-line">
        <input class="title-input" id="note-title" value="${escapeHtml(note.document.title)}" aria-label="Note title" spellcheck="false" autocomplete="off">
        <button class="icon-button title-toggle${favorite ? " is-on" : ""}" data-action="favorite" data-note-id="${escapeHtml(note.document.id)}" title="${favorite ? "Unfavorite" : "Favorite"}" aria-label="${favorite ? "Unfavorite" : "Favorite"}">${icon("star", 17)}</button>
        <button class="icon-button title-toggle${pinned ? " is-on" : ""}" data-action="pin" data-note-id="${escapeHtml(note.document.id)}" title="${pinned ? "Unpin" : "Pin"}" aria-label="${pinned ? "Unpin" : "Pin"}">${icon("pin", 17)}</button>
      </div>
      <div class="note-meta">
        <label class="folder-pick">${icon("folder", 13)}
          <select id="folder-select" aria-label="Note folder">
            <option value=""${note.folder ? "" : " selected"}>Unfiled</option>
            ${this.store.allFolders().map((folder) => `<option value="${escapeHtml(folder)}"${note.folder === folder ? " selected" : ""}>${escapeHtml(folder)}</option>`).join("")}
          </select>
        </label>
        <span class="meta-dot">·</span><span id="head-words">${words} words</span>
        <span class="meta-dot">·</span><span>Updated ${escapeHtml(formatRelativeDate(note.document.updatedAt))}</span>
        ${tags.slice(0, 4).map((tag) => `<button class="meta-tag" data-action="filter" data-filter="tag" data-value="${escapeHtml(tag)}">#${escapeHtml(tag)}</button>`).join("")}
      </div>
    </header>

    <div class="workspace mode-${this.mode}${this.outlineOpen ? " with-inspector" : ""}">
      <section class="editor-pane${this.mode === "preview" ? " is-hidden" : ""}" aria-label="Markdown editor">
        ${this.findOpen ? this.renderFindBar(body) : ""}
        <div class="editor-scroll">
          <textarea id="note-editor" class="note-editor" spellcheck="true" aria-label="Markdown source">${escapeHtml(body)}</textarea>
        </div>
      </section>
      <section class="preview-pane${this.mode === "write" ? " is-hidden" : ""}" aria-label="Preview">
        <article class="preview-page" id="preview-content"></article>
      </section>
      ${this.outlineOpen ? `<aside class="inspector" aria-label="Outline and backlinks">
        <div class="inspector-head"><span>Outline</span><button class="mini-button" data-action="toggle-outline" aria-label="Close inspector">${icon("close", 13)}</button></div>
        <nav class="outline-list" id="outline-list">${this.renderOutline(outline)}</nav>
        <div class="inspector-divider"></div>
        <div class="inspector-head"><span>Backlinks</span><span class="inspector-count">${backlinks.length}</span></div>
        <div class="backlink-list">
          ${backlinks.length ? backlinks.map((note) => `<button class="backlink-row" data-action="open-note" data-note-id="${escapeHtml(note.document.id)}">${icon("backlinks", 13)}<span>${escapeHtml(noteTitle(note))}</span></button>`).join("") : `<p class="sidebar-empty">No notes link here yet.</p>`}
        </div>
        <div class="inspector-divider"></div>
        <div class="inspector-head"><span>Details</span></div>
        <dl class="note-details">
          <dt>Created</dt><dd>${escapeHtml(formatRelativeDate(note.document.createdAt))}</dd>
          <dt>Words</dt><dd>${words}</dd>
          <dt>Charts</dt><dd>${note.document.items.filter((item) => item.kind.type === "chart").length}</dd>
          <dt>Graphs</dt><dd>${note.document.items.filter((item) => item.kind.type === "graph").length}</dd>
          <dt>Versions</dt><dd>${note.versions.length}</dd>
        </dl>
        <button class="inspector-button" data-action="versions">${icon("history", 14)} Version history</button>
      </aside>` : ""}
    </div>
    <footer class="statusbar">
      <span id="save-status" class="save-state">${this.saveState === "saving" ? "Saving…" : this.saveState === "error" ? "Not saved" : "Saved"}</span>
      <span class="status-divider">·</span>
      <span id="word-count">${words} words</span>
      <span class="status-divider">·</span>
      <span id="char-count">${body.length} characters</span>
      <span class="status-spacer"></span>
      <span class="status-note">${icon("info", 12)} Stored in this browser</span>
    </footer>`;
  }

  private renderFindBar(body: string): string {
    void body;
    return `<div class="find-bar" id="find-bar" role="search">
      <label class="find-field">${icon("search", 14)}<input id="find-query" type="search" placeholder="Find in note" aria-label="Find in note" value="${escapeHtml(this.findQuery)}" autocomplete="off"></label>
      <span class="find-count" id="find-count" aria-live="polite">0 / 0</span>
      <button class="mini-button" data-action="find-prev" title="Previous match" aria-label="Previous match">${icon("chevron", 13, "flip")}</button>
      <button class="mini-button" data-action="find-next" title="Next match" aria-label="Next match">${icon("chevron", 13)}</button>
      <label class="find-field find-replace"><input id="find-replace" type="text" placeholder="Replace with" aria-label="Replace with" value="${escapeHtml(this.findReplacement)}" autocomplete="off"></label>
      <button class="text-button" data-action="replace">Replace</button>
      <button class="text-button" data-action="replace-all">All</button>
      <button class="mini-button" data-action="find-close" title="Close find" aria-label="Close find">${icon("close", 13)}</button>
    </div>`;
  }

  private renderOutline(outline: { id: string; level: number; title: string }[]): string {
    if (!outline.length) return `<p class="sidebar-empty">Headings will appear here.</p>`;
    return outline
      .map(
        (entry) =>
          `<button class="outline-row level-${entry.level}" data-heading-id="${escapeHtml(entry.id)}" title="${escapeHtml(entry.title)}">${escapeHtml(entry.title)}</button>`,
      )
      .join("");
  }

  private renderEmpty(): string {
    return `<div class="empty-state">
      <div class="empty-mark">I</div>
      <p class="kicker">Inkdown Web</p>
      <h1>Your notes, in the browser.</h1>
      <p class="empty-lede">Markdown, LaTeX, charts, and live function graphs in one local-first workspace. Nothing leaves this device.</p>
      <div class="empty-actions">
        <button class="primary-button" data-action="new-note">${icon("plus", 15)} New note</button>
        <button class="secondary-button" data-action="import">${icon("download", 15)} Import a file</button>
      </div>
      <p class="empty-hint">Press <kbd>⌘K</kbd> for the command palette · <kbd>⌘N</kbd> for a new note</p>
    </div>`;
  }

  private afterRender(note: NoteRecord | null): void {
    this.applyTheme();
    this.applyTypography();
    if (!note) return;
    this.refreshPreview();
    if (this.findOpen) {
      this.findIndex = 0;
      this.computeFindMatches();
      const input = document.getElementById("find-query") as HTMLInputElement | null;
      input?.focus();
      input?.select();
    }
    if (this.pendingFocus) {
      this.pendingFocus = false;
      this.focusEditorEnd();
    }
    if (this.pendingHeading) {
      const id = this.pendingHeading;
      this.pendingHeading = null;
      requestAnimationFrame(() => {
        document.getElementById(id)?.scrollIntoView({ behavior: "smooth", block: "start" });
      });
    }
    this.updateStatus();
  }

  private filteredNotes(): NoteRecord[] {
    let notes: NoteRecord[];
    switch (this.filter.kind) {
      case "favorites":
        notes = this.store.activeNotes().filter((note) => note.document.isFavorite === true);
        break;
      case "trash":
        notes = this.store.trashedNotes();
        break;
      case "tag":
        notes = this.store.activeNotes().filter((note) =>
          documentTags(note.document).includes(this.filter.value ?? ""),
        );
        break;
      case "folder":
        notes = this.store.folderNotes(this.filter.value ?? "");
        break;
      case "all":
      default:
        notes = this.store.activeNotes();
    }
    const query = this.sidebarQuery.trim().toLowerCase();
    if (query) {
      notes = notes.filter((note) => {
        const haystack = `${note.document.title}\n${documentMarkdown(note.document)}\n${documentTags(note.document).join(" ")}`
          .toLowerCase();
        return haystack.includes(query);
      });
    }
    return notes
      .slice()
      .sort((a, b) => {
        const pinA = a.document.isPinned === true ? 1 : 0;
        const pinB = b.document.isPinned === true ? 1 : 0;
        if (pinA !== pinB) return pinB - pinA;
        return Date.parse(b.document.updatedAt) - Date.parse(a.document.updatedAt);
      });
  }

  private filterLabel(): string {
    switch (this.filter.kind) {
      case "favorites": return "Favorites";
      case "trash": return "Trash";
      case "tag": return `#${this.filter.value}`;
      case "folder": return this.filter.value ?? "Folder";
      default: return "Notes";
    }
  }

  // MARK: - Preview

  private refreshPreview(): void {
    const note = this.store.get(this.activeId);
    const target = document.getElementById("preview-content");
    if (!note || !target) return;
    target.innerHTML = renderDocumentHTML(note.document, {
      assetUrl: (name) => note.assets[name],
    });
    void hydratePreview(target);
    const outlineTarget = document.getElementById("outline-list");
    if (outlineTarget) {
      outlineTarget.innerHTML = this.renderOutline(headings(documentMarkdown(note.document)));
    }
    this.updateStatus();
  }

  private schedulePreview(): void {
    if (this.previewTimer) clearTimeout(this.previewTimer);
    this.previewTimer = setTimeout(() => this.refreshPreview(), 120);
  }

  // MARK: - Save

  private scheduleSave(): void {
    if (this.saveTimer) clearTimeout(this.saveTimer);
    this.saveState = "saving";
    this.updateStatus();
    this.saveTimer = setTimeout(() => {
      this.store.persist();
      this.saveState = this.store.lastError ? "error" : "saved";
      this.updateStatus();
      this.updateTabsAndList();
      if (this.store.lastError) this.notify(this.store.lastError, "error");
    }, 500);
  }

  private updateTabsAndList(): void {
    const tabbar = document.getElementById("tabbar");
    if (tabbar) tabbar.outerHTML = this.renderTabs();
    const list = document.getElementById("note-list");
    if (list) list.innerHTML = this.renderNoteList();
    const head = document.getElementById("head-words");
    const note = this.store.get(this.activeId);
    if (head && note) head.textContent = `${this.store.wordCount(note)} words`;
  }

  private updateStatus(): void {
    const note = this.store.get(this.activeId);
    const status = document.getElementById("save-status");
    if (status) {
      status.textContent = this.saveState === "saving" ? "Saving…" : this.saveState === "error" ? "Not saved" : "Saved";
      status.className = `save-state is-${this.saveState}`;
    }
    if (!note) return;
    const body = documentMarkdown(note.document);
    const wordCount = document.getElementById("word-count");
    if (wordCount) wordCount.textContent = `${this.store.wordCount(note)} words`;
    const charCount = document.getElementById("char-count");
    if (charCount) charCount.textContent = `${body.length} characters`;
  }

  // MARK: - Editing

  private applyEditorValue(value: string, options: { selection?: [number, number]; focus?: boolean } = {}): void {
    if (!this.activeId) return;
    const editor = document.getElementById("note-editor") as HTMLTextAreaElement | null;
    this.store.updateBody(this.activeId, value, { persist: false });
    if (editor) {
      editor.value = value;
      if (options.selection) {
        editor.focus();
        editor.setSelectionRange(options.selection[0], options.selection[1]);
      } else if (options.focus) {
        editor.focus();
      }
    }
    this.syncAutoTitle();
    this.schedulePreview();
    this.scheduleSave();
  }

  private syncAutoTitle(): void {
    const note = this.store.get(this.activeId);
    if (!note || !note.autoTitle) return;
    const input = document.getElementById("note-title") as HTMLInputElement | null;
    if (input && document.activeElement !== input) input.value = note.document.title;
  }

  private focusEditorEnd(): void {
    const editor = document.getElementById("note-editor") as HTMLTextAreaElement | null;
    if (editor) {
      editor.focus();
      editor.setSelectionRange(editor.value.length, editor.value.length);
    } else {
      document.getElementById("note-title")?.focus();
    }
  }

  private applyFormat(format: string): void {
    const editor = document.getElementById("note-editor") as HTMLTextAreaElement | null;
    if (!editor) {
      this.notify("Switch to Write or Split to format text.", "info");
      return;
    }
    const value = editor.value;
    const start = editor.selectionStart;
    const end = editor.selectionEnd;
    const selected = value.slice(start, end);

    const wrap = (prefix: string, suffix: string, placeholder: string) => {
      const inner = selected || placeholder;
      const next = `${value.slice(0, start)}${prefix}${inner}${suffix}${value.slice(end)}`;
      this.applyEditorValue(next, {
        selection: [start + prefix.length, start + prefix.length + inner.length],
        focus: true,
      });
    };

    const prefixLines = (prefix: string) => {
      const lineStart = value.lastIndexOf("\n", start - 1) + 1;
      const lineEndIndex = value.indexOf("\n", end);
      const lineEnd = lineEndIndex === -1 ? value.length : lineEndIndex;
      const block = value.slice(lineStart, lineEnd);
      const lines = block.split("\n");
      const allPrefixed = lines.every((line) => line.startsWith(prefix));
      const replaced = lines.map((line) => (allPrefixed ? line.slice(prefix.length) : `${prefix}${line}`)).join("\n");
      const next = `${value.slice(0, lineStart)}${replaced}${value.slice(lineEnd)}`;
      this.applyEditorValue(next, {
        selection: [lineStart, lineStart + replaced.length],
        focus: true,
      });
    };

    switch (format) {
      case "bold": wrap("**", "**", "bold text"); break;
      case "italic": wrap("*", "*", "italic text"); break;
      case "code": wrap("`", "`", "code"); break;
      case "math": wrap("$", "$", "x^2"); break;
      case "heading": prefixLines("## "); break;
      case "quote": prefixLines("> "); break;
      case "list": prefixLines("- "); break;
      case "task": prefixLines("- [ ] "); break;
      case "link": wrap("[", "](https://example.com)", "link text"); break;
      case "table":
        this.applyEditorValue(
          `${value.slice(0, start)}| Column | Column |\n| --- | --- |\n|  |  |\n${value.slice(end)}`,
          { focus: true },
        );
        break;
      case "hr":
        this.applyEditorValue(`${value.slice(0, start)}---\n${value.slice(end)}`, { focus: true });
        break;
    }
  }

  private insertAtCursor(text: string): void {
    const editor = document.getElementById("note-editor") as HTMLTextAreaElement | null;
    if (!editor) {
      const note = this.store.get(this.activeId);
      if (!note) return;
      this.applyEditorValue(`${documentMarkdown(note.document)}${text}`);
      return;
    }
    const start = editor.selectionStart;
    const end = editor.selectionEnd;
    const value = editor.value;
    const prefix = start > 0 && !value.slice(0, start).endsWith("\n") ? "\n\n" : "";
    const suffix = end < value.length && !value.slice(end).startsWith("\n") ? "\n\n" : "\n";
    const inserted = `${prefix}${text}${suffix}`;
    const next = `${value.slice(0, start)}${inserted}${value.slice(end)}`;
    this.applyEditorValue(next, { selection: [start + inserted.length, start + inserted.length], focus: true });
  }

  private addChartBlock(): void {
    if (!this.activeId) return;
    const chart = starterChart("line");
    chart.title = "Untitled chart";
    const item = chartItem(chart);
    item.y = 200 + this.store.get(this.activeId)!.document.items.length * 40;
    this.store.addItem(this.activeId, item);
    this.render();
    openChartEditor(this, this.activeId, item.id);
  }

  private addGraphBlock(): void {
    if (!this.activeId) return;
    const graph = starterGraph();
    const item = graphItem(graph);
    item.y = 200 + this.store.get(this.activeId)!.document.items.length * 40;
    this.store.addItem(this.activeId, item);
    this.render();
    openGraphEditor(this, this.activeId, item.id);
  }

  private pickImage(): void {
    if (!this.activeId) return;
    const input = document.createElement("input");
    input.type = "file";
    input.accept = "image/*";
    input.addEventListener("change", () => {
      const file = input.files?.[0];
      if (file) void this.importImage(file);
    });
    input.click();
  }

  private async importImage(file: File): Promise<void> {
    if (!this.activeId) return;
    if (file.size > 4 * 1024 * 1024) {
      this.notify("Images larger than 4 MB may not fit in browser storage.", "error");
    }
    const dataUrl = await readFileAsDataURL(file);
    const name = this.store.addAsset(this.activeId, file.name || "image.png", dataUrl);
    if (!name) {
      this.notify(this.store.lastError ?? "The image could not be stored.", "error");
      return;
    }
    this.insertAtCursor(`![[${name}]]`);
    this.notify(`Added ${name}`, "success");
  }

  // MARK: - Find

  private computeFindMatches(): void {
    const editor = document.getElementById("note-editor") as HTMLTextAreaElement | null;
    const count = document.getElementById("find-count");
    this.findMatches = [];
    if (!editor || !this.findQuery) {
      if (count) count.textContent = "0 / 0";
      return;
    }
    const value = editor.value.toLowerCase();
    const query = this.findQuery.toLowerCase();
    let index = 0;
    while (index <= value.length - query.length) {
      const found = value.indexOf(query, index);
      if (found === -1) break;
      this.findMatches.push(found);
      index = found + Math.max(1, query.length);
    }
    if (this.findIndex >= this.findMatches.length) this.findIndex = 0;
    if (count) count.textContent = `${this.findMatches.length ? this.findIndex + 1 : 0} / ${this.findMatches.length}`;
    if (this.findMatches.length) this.selectFindMatch(this.findIndex, false);
  }

  private selectFindMatch(index: number, focus = true): void {
    const editor = document.getElementById("note-editor") as HTMLTextAreaElement | null;
    if (!editor || !this.findMatches.length) return;
    const normalized = ((index % this.findMatches.length) + this.findMatches.length) % this.findMatches.length;
    this.findIndex = normalized;
    const start = this.findMatches[normalized];
    if (focus) editor.focus();
    editor.setSelectionRange(start, start + this.findQuery.length);
    const line = editor.value.slice(0, start).split("\n").length;
    const lineHeight = Number.parseFloat(getComputedStyle(editor).lineHeight) || 24;
    editor.scrollTop = Math.max(0, line * lineHeight - editor.clientHeight / 2);
    const count = document.getElementById("find-count");
    if (count) count.textContent = `${normalized + 1} / ${this.findMatches.length}`;
  }

  private replaceCurrentMatch(): void {
    const editor = document.getElementById("note-editor") as HTMLTextAreaElement | null;
    if (!editor || !this.findQuery) return;
    const value = editor.value;
    const selected = value.slice(editor.selectionStart, editor.selectionEnd);
    let start: number;
    if (selected.toLowerCase() === this.findQuery.toLowerCase()) {
      start = editor.selectionStart;
    } else if (this.findMatches.length) {
      start = this.findMatches[this.findIndex] ?? -1;
    } else {
      start = -1;
    }
    if (start < 0) return;
    const next = `${value.slice(0, start)}${this.findReplacement}${value.slice(start + this.findQuery.length)}`;
    const caret = start + this.findReplacement.length;
    this.applyEditorValue(next, { selection: [caret, caret], focus: true });
    this.findIndex = 0;
    setTimeout(() => this.computeFindMatches(), 0);
  }

  private replaceAllMatches(): void {
    const editor = document.getElementById("note-editor") as HTMLTextAreaElement | null;
    if (!editor || !this.findQuery) return;
    const pattern = new RegExp(this.findQuery.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "gi");
    const matches = editor.value.match(pattern)?.length ?? 0;
    if (!matches) {
      this.notify("No matches to replace.", "info");
      return;
    }
    const next = editor.value.replace(pattern, this.findReplacement);
    this.applyEditorValue(next, { focus: true });
    this.notify(`Replaced ${matches} occurrence${matches === 1 ? "" : "s"}.`, "success");
    setTimeout(() => this.computeFindMatches(), 0);
  }

  // MARK: - Graph interaction

  private graphItemFor(itemId: string) {
    const note = this.store.get(this.activeId);
    if (!note) return null;
    const item = note.document.items.find((entry) => entry.id === itemId);
    if (!item || item.kind.type !== "graph") return null;
    return { note, item, graph: item.kind.data };
  }

  private refreshGraph(itemId: string): void {
    const entry = this.graphItemFor(itemId);
    if (!entry) return;
    const card = document.querySelector(`[data-item-id="${cssEscape(itemId)}"] .graph-svg`);
    if (card) {
      const replacement = document.createElement("div");
      replacement.innerHTML = graphSVG(entry.graph, itemId);
      const svg = replacement.firstElementChild;
      if (svg) card.replaceWith(svg);
    }
  }

  private persistSoon(): void {
    if (this.saveTimer) clearTimeout(this.saveTimer);
    this.saveState = "saving";
    this.updateStatus();
    this.saveTimer = setTimeout(() => {
      this.store.persist();
      this.saveState = this.store.lastError ? "error" : "saved";
      this.updateStatus();
    }, 400);
  }

  private handleGraphPointerDown(event: PointerEvent): void {
    if (event.button !== 0) return;
    const target = event.target as Element;
    const svg = target.closest("[data-graph-svg]");
    if (!svg) return;
    const itemId = svg.getAttribute("data-graph-svg");
    const entry = itemId ? this.graphItemFor(itemId) : null;
    if (!entry || !itemId) return;
    const rect = svg.getBoundingClientRect();
    this.graphDrag = {
      noteId: entry.note.document.id,
      itemId,
      startX: event.clientX,
      startY: event.clientY,
      viewport: { ...entry.graph.viewport },
      width: Math.max(1, rect.width),
      height: Math.max(1, rect.height),
    };
    const move = (moveEvent: PointerEvent) => {
      if (!this.graphDrag) return;
      const graph = this.graphItemFor(this.graphDrag.itemId)?.graph;
      if (!graph) return;
      const dx = ((moveEvent.clientX - this.graphDrag.startX) / this.graphDrag.width) * (this.graphDrag.viewport.xMax - this.graphDrag.viewport.xMin);
      const dy = ((moveEvent.clientY - this.graphDrag.startY) / this.graphDrag.height) * (this.graphDrag.viewport.yMax - this.graphDrag.viewport.yMin);
      graph.viewport = {
        xMin: this.graphDrag.viewport.xMin - dx,
        xMax: this.graphDrag.viewport.xMax - dx,
        yMin: this.graphDrag.viewport.yMin + dy,
        yMax: this.graphDrag.viewport.yMax + dy,
      };
      this.refreshGraph(this.graphDrag.itemId);
      event.preventDefault();
    };
    const up = () => {
      this.graphDrag = null;
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerup", up);
      this.persistSoon();
    };
    window.addEventListener("pointermove", move);
    window.addEventListener("pointerup", up, { once: true });
    event.preventDefault();
  }

  private handleGraphWheel(event: WheelEvent): void {
    const target = event.target as Element;
    const svg = target.closest("[data-graph-svg]");
    if (!svg) return;
    const itemId = svg.getAttribute("data-graph-svg");
    const entry = itemId ? this.graphItemFor(itemId) : null;
    if (!entry || !itemId) return;
    event.preventDefault();
    const rect = svg.getBoundingClientRect();
    const fx = (event.clientX - rect.left) / Math.max(1, rect.width);
    const fy = (event.clientY - rect.top) / Math.max(1, rect.height);
    const viewport = entry.graph.viewport;
    const anchorX = viewport.xMin + fx * (viewport.xMax - viewport.xMin);
    const anchorY = viewport.yMax - fy * (viewport.yMax - viewport.yMin);
    const factor = event.deltaY > 0 ? 1.12 : 0.89;
    entry.graph.viewport = {
      xMin: anchorX - (anchorX - viewport.xMin) * factor,
      xMax: anchorX + (viewport.xMax - anchorX) * factor,
      yMin: anchorY - (anchorY - viewport.yMin) * factor,
      yMax: anchorY + (viewport.yMax - anchorY) * factor,
    };
    this.refreshGraph(itemId);
    this.persistSoon();
  }

  // MARK: - Events

  private attachEvents(): void {
    this.root.addEventListener("click", (event) => this.handleClick(event));
    this.root.addEventListener("input", (event) => this.handleInput(event));
    this.root.addEventListener("change", (event) => this.handleChange(event));
    this.root.addEventListener("paste", (event) => this.handlePaste(event));
    this.root.addEventListener("wheel", (event) => this.handleGraphWheel(event), { passive: false });
    this.root.addEventListener("pointerdown", (event) => this.handleGraphPointerDown(event));

    document.addEventListener("keydown", (event) => this.handleShortcut(event));
    document.addEventListener("click", (event) => {
      const target = event.target as Element;
      if (!target.closest("details.menu")) {
        document.querySelectorAll("details.menu[open]").forEach((details) => details.removeAttribute("open"));
      }
    });
    window.matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => {
      if (this.store.settings.theme === "system") this.applyTheme();
    });
  }

  private handleShortcut(event: KeyboardEvent): void {
    if (document.querySelector(".modal-backdrop")) return;
    const modifier = event.metaKey || event.ctrlKey;
    const key = event.key.toLowerCase();
    if (modifier && key === "k") {
      event.preventDefault();
      this.openPalette();
      return;
    }
    if (modifier && key === "n") {
      event.preventDefault();
      this.createNote();
      return;
    }
    if (modifier && key === "s") {
      event.preventDefault();
      this.promptSaveVersion();
      return;
    }
    if (modifier && key === "f") {
      event.preventDefault();
      this.openFindFromSelection();
      return;
    }
    if (modifier && key === "m" && !event.shiftKey) {
      if (isEditableTarget(event.target)) {
        event.preventDefault();
        this.applyFormat("math");
      }
      return;
    }
    if (modifier && (key === "b" || key === "i") && isEditableTarget(event.target)) {
      event.preventDefault();
      this.applyFormat(key === "b" ? "bold" : "italic");
      return;
    }
    if (key === "escape" && this.findOpen) {
      this.findOpen = false;
      this.render();
    }
  }

  private handleClick(event: MouseEvent): void {
    const target = event.target as Element;
    const link = target.closest<HTMLElement>("[data-wikilink]");
    if (link) {
      event.preventDefault();
      this.navigateWikiLink(link.dataset.wikilink ?? "");
      return;
    }
    const tag = target.closest<HTMLElement>("[data-tag]");
    if (tag) {
      event.preventDefault();
      this.filter = { kind: "tag", value: tag.dataset.tag ?? "" };
      this.render();
      return;
    }
    const task = target.closest<HTMLElement>(".task-checkbox[data-task-index]");
    if (task) {
      event.preventDefault();
      this.toggleTask(Number(task.dataset.taskIndex));
      return;
    }
    const copy = target.closest<HTMLElement>("[data-copy-code]");
    if (copy) {
      const code = copy.closest(".code-block")?.querySelector("code")?.textContent ?? "";
      void navigator.clipboard.writeText(code).then(() => this.notify("Code copied.", "success"));
      return;
    }
    const edit = target.closest<HTMLElement>("[data-edit-item]");
    if (edit) {
      event.preventDefault();
      this.editItem(edit.dataset.editItem ?? "");
      return;
    }
    const heading = target.closest<HTMLElement>("[data-heading-id]");
    if (heading) {
      event.preventDefault();
      this.jumpToHeading(heading.dataset.headingId ?? "");
      return;
    }

    const actionElement = target.closest<HTMLElement>("[data-action]");
    if (!actionElement) return;
    const action = actionElement.dataset.action;
    switch (action) {
      case "new-note":
        this.createNote();
        break;
      case "open-note":
        this.openNote(actionElement.dataset.noteId ?? "");
        break;
      case "close-tab": {
        const id = actionElement.dataset.noteId ?? "";
        this.store.closeTab(id);
        this.activeId = this.store.session.activeId;
        this.store.setSession({ activeId: this.activeId });
        this.render();
        break;
      }
      case "favorite": {
        const id = actionElement.dataset.noteId ?? this.activeId ?? "";
        const note = this.store.get(id);
        if (note) {
          this.store.setFavorite(id, note.document.isFavorite !== true);
          this.render();
        }
        break;
      }
      case "pin": {
        const id = actionElement.dataset.noteId ?? this.activeId ?? "";
        const note = this.store.get(id);
        if (note) {
          this.store.setPinned(id, note.document.isPinned !== true);
          this.render();
        }
        break;
      }
      case "filter":
        this.filter = {
          kind: (actionElement.dataset.filter as Filter["kind"]) ?? "all",
          ...(actionElement.dataset.value ? { value: actionElement.dataset.value } : {}),
        };
        this.render();
        break;
      case "toggle-sidebar":
        this.store.updateSettings({ showSidebar: !this.store.settings.showSidebar });
        this.render();
        break;
      case "toggle-outline":
        this.outlineOpen = !this.outlineOpen;
        this.store.updateSettings({ showOutline: this.outlineOpen });
        this.render();
        break;
      case "set-mode": {
        const mode = actionElement.dataset.mode as EditorMode;
        if (["write", "split", "preview"].includes(mode)) {
          this.mode = mode;
          this.store.setSession({ mode });
          this.render();
        }
        break;
      }
      case "format":
        this.applyFormat(actionElement.dataset.format ?? "");
        break;
      case "insert-chart":
        this.addChartBlock();
        break;
      case "insert-graph":
        this.addGraphBlock();
        break;
      case "insert-image":
        this.pickImage();
        break;
      case "find-open":
        this.openFindFromSelection();
        break;
      case "find-close":
        this.findOpen = false;
        this.render();
        break;
      case "find-next":
        this.selectFindMatch(this.findIndex + 1, true);
        break;
      case "find-prev":
        this.selectFindMatch(this.findIndex - 1, true);
        break;
      case "replace":
        this.replaceCurrentMatch();
        break;
      case "replace-all":
        this.replaceAllMatches();
        break;
      case "export":
        this.exportCurrent(actionElement.dataset.format ?? "md");
        break;
      case "save-version":
        this.promptSaveVersion();
        break;
      case "versions":
        if (this.activeId) this.openVersions(this.activeId);
        break;
      case "duplicate": {
        const copy = this.activeId ? this.store.duplicate(this.activeId) : null;
        if (copy) {
          this.store.open(copy.document.id);
          this.activeId = copy.document.id;
          this.render();
          this.notify("Note duplicated.", "success");
        }
        break;
      }
      case "copy-markdown": {
        const note = this.store.get(this.activeId);
        if (note) {
          void navigator.clipboard.writeText(documentMarkdown(note.document)).then(() => this.notify("Markdown copied.", "success"));
        }
        break;
      }
      case "trash-note": {
        if (!this.activeId) break;
        const note = this.store.get(this.activeId);
        openConfirm(this, {
          title: "Move to trash?",
          message: `“${note ? noteTitle(note) : "This note"}” will be kept in Trash until you restore or delete it.`,
          confirmLabel: "Move to trash",
          danger: true,
          onConfirm: () => {
            if (this.activeId) this.store.trash(this.activeId);
            this.activeId = this.store.session.activeId;
            this.render();
          },
        });
        break;
      }
      case "restore-note": {
        const id = actionElement.dataset.noteId ?? "";
        this.store.restore(id);
        this.filter = { kind: "all" };
        this.render();
        this.notify("Note restored.", "success");
        break;
      }
      case "delete-forever":
        openConfirm(this, {
          title: "Delete permanently?",
          message: "This note and its version history will be removed from this browser. This cannot be undone.",
          confirmLabel: "Delete forever",
          danger: true,
          onConfirm: () => {
            this.store.deleteForever(actionElement.dataset.noteId ?? "");
            this.render();
          },
        });
        break;
      case "import":
        this.importFilePicker();
        break;
      case "settings":
        this.openSettings();
        break;
      case "graph":
        this.openGraph();
        break;
      case "search-all":
        this.openSearch();
        break;
      case "palette":
        this.openPalette();
        break;
      case "add-folder":
        openPrompt(this, {
          title: "New folder",
          label: "Folder name",
          placeholder: "Study / Physics",
          confirmLabel: "Create folder",
          onSubmit: (value) => {
            const folder = this.store.createFolder(value);
            if (folder) {
              this.filter = { kind: "folder", value: folder };
              this.render();
            }
          },
        });
        break;
      case "folder-menu":
        openFolderMenu(this, actionElement.dataset.value ?? "");
        break;
      default:
        break;
    }
  }

  private handleInput(event: Event): void {
    const target = event.target as HTMLElement;
    if (target.id === "sidebar-search") {
      this.sidebarQuery = (target as HTMLInputElement).value;
      const list = document.getElementById("note-list");
      if (list) list.innerHTML = this.renderNoteList();
      return;
    }
    if (target.id === "note-editor") {
      const editor = target as HTMLTextAreaElement;
      if (!this.activeId) return;
      this.store.updateBody(this.activeId, editor.value, { persist: false });
      this.syncAutoTitle();
      this.schedulePreview();
      this.scheduleSave();
      this.updateStatus();
      return;
    }
    if (target.id === "note-title") {
      if (!this.activeId) return;
      this.store.updateTitle(this.activeId, (target as HTMLInputElement).value, true, false);
      this.scheduleSave();
      return;
    }
    if (target.id === "find-query") {
      this.findQuery = (target as HTMLInputElement).value;
      this.findIndex = 0;
      this.computeFindMatches();
      return;
    }
    if (target.id === "find-replace") {
      this.findReplacement = (target as HTMLInputElement).value;
      return;
    }
    if (target.matches("[data-graph-param]")) {
      const input = target as HTMLInputElement;
      const itemId = input.dataset.graphId ?? "";
      const index = Number(input.dataset.graphParam ?? "-1");
      const entry = this.graphItemFor(itemId);
      if (!entry || index < 0 || !entry.graph.parameters[index]) return;
      entry.graph.parameters[index].value = Number(input.value);
      const output = input.closest(".graph-parameter")?.querySelector("output");
      if (output) output.textContent = Number(Number(input.value).toFixed(3)).toString();
      this.refreshGraph(itemId);
      this.persistSoon();
    }
  }

  private handleChange(event: Event): void {
    const target = event.target as HTMLElement;
    if (target.id === "folder-select" && this.activeId) {
      this.store.moveToFolder(this.activeId, (target as HTMLSelectElement).value);
      this.render();
    }
  }

  private handlePaste(event: ClipboardEvent): void {
    const target = event.target as HTMLElement;
    if (target.id !== "note-editor" || !this.activeId) return;
    const files = Array.from(event.clipboardData?.files ?? []).filter((file) => file.type.startsWith("image/"));
    if (!files.length) return;
    event.preventDefault();
    for (const file of files) {
      void this.importImage(file);
    }
  }

  // MARK: - Actions

  private createNote(): void {
    const note = this.store.createNote();
    this.store.open(note.document.id);
    this.activeId = note.document.id;
    this.filter = { kind: "all" };
    this.sidebarQuery = "";
    this.mode = "split";
    this.store.setSession({ mode: this.mode });
    this.pendingFocus = true;
    this.render();
  }

  private navigateWikiLink(target: string): void {
    const existing = this.store.noteByWikiTarget(target);
    if (existing) {
      this.openNote(existing.document.id);
      return;
    }
    const title = target.split("#")[0].split("/").pop()?.trim() || "New note";
    const current = this.store.get(this.activeId);
    const note = this.store.createNote({ title, folder: current?.folder ?? "" });
    const body = `# ${title}\n\n`;
    this.store.updateBody(note.document.id, body);
    this.store.open(note.document.id);
    this.activeId = note.document.id;
    this.render();
    this.notify(`Created “${title}”.`, "success");
  }

  private toggleTask(index: number): void {
    const note = this.store.get(this.activeId);
    if (!note || Number.isNaN(index)) return;
    const body = documentMarkdown(note.document);
    const updated = togglingTask(body, index);
    if (updated === null) return;
    this.applyEditorValue(updated);
  }

  private editItem(itemId: string): void {
    const note = this.store.get(this.activeId);
    if (!note || !this.activeId) return;
    const item = note.document.items.find((entry) => entry.id === itemId);
    if (!item) return;
    if (item.kind.type === "chart") openChartEditor(this, this.activeId, itemId);
    else if (item.kind.type === "graph") openGraphEditor(this, this.activeId, itemId);
  }

  private jumpToHeading(id: string): void {
    if (this.mode === "write") {
      this.mode = "split";
      this.store.setSession({ mode: this.mode });
      this.pendingHeading = id;
      this.render();
      return;
    }
    document.getElementById(id)?.scrollIntoView({ behavior: "smooth", block: "start" });
  }

  private openFindFromSelection(): void {
    const editor = document.getElementById("note-editor") as HTMLTextAreaElement | null;
    const selection = editor ? editor.value.slice(editor.selectionStart, editor.selectionEnd) : "";
    if (selection && !selection.includes("\n")) this.findQuery = selection;
    this.findOpen = true;
    this.findIndex = 0;
    this.render();
  }

  private exportCurrent(format: string): void {
    const note = this.store.get(this.activeId);
    if (!note) return;
    const selection = EXPORT_FORMATS.find((entry) => entry.id === format) ?? EXPORT_FORMATS[0];
    const result = exportNote(note, selection.id);
    downloadFile(safeFilename(note.document.title, result.extension), result.content, result.mime);
    this.notify(`Exported ${safeFilename(note.document.title, result.extension)}.`, "success");
    document.querySelectorAll("details.menu[open]").forEach((details) => details.removeAttribute("open"));
  }

  private promptSaveVersion(): void {
    if (!this.activeId) return;
    const now = new Date().toLocaleString([], {
      month: "short", day: "numeric", hour: "numeric", minute: "2-digit",
    });
    openPrompt(this, {
      title: "Save a version",
      label: "Label (optional)",
      placeholder: now,
      confirmLabel: "Save version",
      onSubmit: (value) => {
        if (!this.activeId) return;
        this.store.saveVersion(this.activeId, value || now);
        this.render();
        this.notify("Version saved.", "success");
      },
    });
  }

  private importFilePicker(): void {
    const input = document.createElement("input");
    input.type = "file";
    input.accept = ".inkdown,.md,.markdown,.txt,application/json,text/markdown,text/plain";
    input.addEventListener("change", () => {
      const file = input.files?.[0];
      if (!file) return;
      const reader = new FileReader();
      reader.onload = () => {
        const text = String(reader.result ?? "");
        const isInkdown = file.name.toLowerCase().endsWith(".inkdown");
        const note = isInkdown ? this.store.importInkdown(text, file.name) : this.store.importMarkdown(text, file.name);
        if (!note) {
          this.notify("That file is not a valid Inkdown document.", "error");
          return;
        }
        this.store.open(note.document.id);
        this.activeId = note.document.id;
        this.filter = { kind: "all" };
        this.render();
        this.notify(`Imported ${file.name}.`, "success");
      };
      reader.readAsText(file);
    });
    input.click();
  }

  private commands(): Command[] {
    const note = this.store.get(this.activeId);
    const commands: Command[] = [
      { id: "new", label: "New note", hint: "⌘N", keywords: "create blank", run: () => this.createNote() },
      {
        id: "daily",
        label: "Daily note",
        hint: "Open or create today's note",
        keywords: "journal today",
        run: () => {
          const title = new Date().toLocaleDateString([], { year: "numeric", month: "long", day: "numeric" });
          const existing = this.store.noteByTitle(title);
          if (existing) {
            this.openNote(existing.document.id);
            return;
          }
          const created = this.store.createNote({ title, body: `# ${title}\n\n## Plans\n\n- [ ] \n` });
          this.store.open(created.document.id);
          this.activeId = created.document.id;
          this.render();
        },
      },
      { id: "search", label: "Search all notes", hint: "Find & replace", run: () => this.openSearch() },
      { id: "palette", label: "Command palette", hint: "⌘K", run: () => this.openPalette() },
      { id: "graph", label: "Note graph", keywords: "links map", run: () => this.openGraph() },
      { id: "mode-write", label: "View: Write", run: () => this.setMode("write") },
      { id: "mode-split", label: "View: Split", run: () => this.setMode("split") },
      { id: "mode-preview", label: "View: Preview", run: () => this.setMode("preview") },
      { id: "outline", label: "Toggle outline", run: () => { this.outlineOpen = !this.outlineOpen; this.store.updateSettings({ showOutline: this.outlineOpen }); this.render(); } },
      { id: "insert-chart", label: "Insert chart", keywords: "graph plot data", run: () => this.addChartBlock() },
      { id: "insert-graph", label: "Insert function graph", keywords: "plot math function", run: () => this.addGraphBlock() },
      { id: "insert-image", label: "Insert image", keywords: "paste picture", run: () => this.pickImage() },
      { id: "export-md", label: "Export Markdown", run: () => this.exportCurrent("md") },
      { id: "export-html", label: "Export standalone HTML", run: () => this.exportCurrent("html") },
      { id: "export-inkdown", label: "Export .inkdown", run: () => this.exportCurrent("inkdown") },
      { id: "export-text", label: "Export plain text", run: () => this.exportCurrent("txt") },
      { id: "version", label: "Save a named version", hint: "⌘S", run: () => this.promptSaveVersion() },
      { id: "settings", label: "Settings", run: () => this.openSettings() },
      {
        id: "theme",
        label: "Toggle light and dark",
        run: () => {
          const next = document.documentElement.dataset.theme === "dark" ? "light" : "dark";
          this.store.updateSettings({ theme: next });
          this.applyTheme();
        },
      },
    ];
    if (note) {
      commands.push(
        { id: "duplicate", label: "Duplicate current note", run: () => { const copy = this.activeId ? this.store.duplicate(this.activeId) : null; if (copy) { this.store.open(copy.document.id); this.activeId = copy.document.id; this.render(); } } },
        { id: "versions", label: "Version history", run: () => this.activeId && this.openVersions(this.activeId) },
        { id: "trash", label: "Move current note to trash", keywords: "delete", run: () => { if (this.activeId) { this.store.trash(this.activeId); this.activeId = this.store.session.activeId; this.render(); } } },
      );
    }
    for (const candidate of this.store.activeNotes()) {
      commands.push({
        id: `open-${candidate.document.id}`,
        label: candidate.document.title,
        hint: candidate.folder || "Note",
        keywords: "open switch",
        run: () => this.openNote(candidate.document.id),
      });
    }
    return commands;
  }

  private setMode(mode: EditorMode): void {
    this.mode = mode;
    this.store.setSession({ mode });
    this.render();
  }
}

function readFileAsDataURL(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result ?? ""));
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(file);
  });
}

function cssEscape(value: string): string {
  const escape = (globalThis as { CSS?: { escape?: (input: string) => string } }).CSS?.escape;
  return escape ? escape(value) : value.replace(/[^a-zA-Z0-9_-]/g, "\\$&");
}

