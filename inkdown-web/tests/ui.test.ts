// @vitest-environment jsdom
import { beforeEach, expect, it, vi } from "vitest";
import { InkdownApp } from "../src/ui/app";

function stubMatchMedia(): void {
  Object.defineProperty(window, "matchMedia", {
    configurable: true,
    value: (query: string) => ({
      matches: false,
      media: query,
      onchange: null,
      addListener: () => undefined,
      removeListener: () => undefined,
      addEventListener: () => undefined,
      removeEventListener: () => undefined,
      dispatchEvent: () => false,
    }),
  });
}

class MemoryStorage {
  private map = new Map<string, string>();
  getItem(key: string) { return this.map.get(key) ?? null; }
  setItem(key: string, value: string) { this.map.set(key, value); }
  removeItem(key: string) { this.map.delete(key); }
  clear() { this.map.clear(); }
  key(index: number) { return [...this.map.keys()][index] ?? null; }
  get length() { return this.map.size; }
}

beforeEach(() => {
  vi.stubGlobal("localStorage", new MemoryStorage());
  document.documentElement.removeAttribute("data-theme");
  document.body.innerHTML = '<div id="app"></div><div id="toast" class="toast"></div>';
  stubMatchMedia();
  Element.prototype.scrollIntoView = vi.fn();
  globalThis.requestAnimationFrame = ((callback: FrameRequestCallback) =>
    setTimeout(() => callback(0), 0) as unknown as number) as typeof requestAnimationFrame;
});

it("boots the welcome note and wires the editor, modes, and dialogs", () => {
  const root = document.getElementById("app") as HTMLElement;
  const app = new InkdownApp(root);

  expect(document.querySelector(".sidebar")).not.toBeNull();
  expect((document.getElementById("note-title") as HTMLInputElement).value).toBe("Welcome to Inkdown");
  expect(document.querySelector("#note-editor")).not.toBeNull();
  expect(document.querySelector(".preview-page")).not.toBeNull();

  (document.querySelector(".new-note") as HTMLButtonElement).click();
  expect(app.activeNoteId()).toBeTruthy();
  expect((document.getElementById("note-title") as HTMLInputElement).value).toBe("Untitled");

  const editor = document.getElementById("note-editor") as HTMLTextAreaElement;
  editor.value = "# Smoke test\n\nEdited in the browser.";
  editor.dispatchEvent(new Event("input", { bubbles: true }));
  const note = app.store.get(app.activeNoteId() ?? "");
  expect(note?.document.title).toBe("Smoke test");
  expect(note?.document.items.some((item) => item.kind.type === "paragraph" && item.kind.data.markdown.includes("Edited in the browser."))).toBe(true);

  (document.querySelector('[data-action="set-mode"][data-mode="preview"]') as HTMLButtonElement).click();
  expect(document.querySelector(".workspace")?.classList.contains("mode-preview")).toBe(true);

  (document.querySelector('[data-action="settings"]') as HTMLButtonElement).click();
  expect(document.querySelector(".modal-backdrop")).not.toBeNull();
  (document.querySelector("[data-modal-close]") as HTMLButtonElement).click();
  expect(document.querySelector(".modal-backdrop")).toBeNull();

  document.dispatchEvent(new KeyboardEvent("keydown", { key: "k", metaKey: true, bubbles: true }));
  expect(document.getElementById("palette-input")).not.toBeNull();
  expect(document.querySelectorAll(".palette-row").length).toBeGreaterThan(0);
  (document.querySelector("[data-modal-close]") as HTMLButtonElement).click();

  (document.querySelector('[data-action="insert-chart"]') as HTMLButtonElement).click();
  expect(document.getElementById("chart-form")).not.toBeNull();
  (document.getElementById("chart-save") as HTMLButtonElement).click();
  expect(document.querySelector(".modal-backdrop")).toBeNull();
  expect(app.store.get(app.activeNoteId() ?? "")?.document.items.some((item) => item.kind.type === "chart")).toBe(true);

  (document.querySelector('[data-action="insert-graph"]') as HTMLButtonElement).click();
  expect(document.getElementById("graph-form")).not.toBeNull();
  (document.getElementById("graph-save") as HTMLButtonElement).click();
  expect(document.querySelector(".modal-backdrop")).toBeNull();
  expect(app.store.get(app.activeNoteId() ?? "")?.document.items.some((item) => item.kind.type === "graph")).toBe(true);

  (document.querySelector('[data-action="versions"]') as HTMLButtonElement).click();
  expect(document.querySelector(".modal-head h2")?.textContent).toBe("Version history");
  (document.querySelector("[data-modal-close]") as HTMLButtonElement).click();
});
