import type { InkdownStore } from "../store";

export type FilterKind = "all" | "favorites" | "trash" | "tag" | "folder";

export interface Filter {
  kind: FilterKind;
  value?: string;
}

export type ToastKind = "info" | "success" | "error";

export interface DialogHost {
  store: InkdownStore;
  refresh(): void;
  openNote(id: string): void;
  notify(message: string, kind?: ToastKind): void;
  setFilter(filter: Filter): void;
  activeNoteId(): string | null;
  openPalette(): void;
  openSearch(): void;
  openGraph(): void;
  openSettings(): void;
  openVersions(noteId: string): void;
  insertChart(): void;
  insertGraph(): void;
  insertImage(): void;
}

export interface Command {
  id: string;
  label: string;
  hint?: string;
  keywords?: string;
  run(): void;
}
