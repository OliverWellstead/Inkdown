// Small stroke icons in the Inkdown visual language (24×24, 1.6 stroke).

const PATHS: Record<string, string> = {
  note: '<path d="M6 3h8l4 4v14a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1Z"/><path d="M14 3v5h5M8 12h8M8 16h5"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  search: '<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4.5 4.5"/>',
  star: '<path d="m12 3.6 2.5 5.1 5.6.8-4.1 4 1 5.6-5-2.7-5 2.7 1-5.6-4.1-4 5.6-.8Z"/>',
  pin: '<path d="M9 3h6l-1 6 3 3v2H7v-2l3-3-1-6ZM12 14v7"/>',
  folder: '<path d="M3.5 7a1.5 1.5 0 0 1 1.5-1.5h4l2 2.5h8A1.5 1.5 0 0 1 20.5 9.5v8A1.5 1.5 0 0 1 19 19H5a1.5 1.5 0 0 1-1.5-1.5V7Z"/>',
  tag: '<path d="m4 4 7 0 9 9-7 7-9-9V4Z"/><circle cx="8.2" cy="8.2" r="1.2"/>',
  trash: '<path d="M4 7h16M9 7V4h6v3M6 7l1 14h10l1-14M10 11v6M14 11v6"/>',
  graph: '<circle cx="6" cy="17" r="2.4"/><circle cx="12" cy="6" r="2.4"/><circle cx="18" cy="15" r="2.4"/><path d="m7.7 15 2.8-6.7M13.9 7.7 16.6 13"/>',
  settings: '<circle cx="12" cy="12" r="3"/><path d="M12 2.5v3M12 18.5v3M2.5 12h3M18.5 12h3M5.2 5.2l2.1 2.1M16.7 16.7l2.1 2.1M18.8 5.2l-2.1 2.1M7.3 16.7l-2.1 2.1"/>',
  close: '<path d="M6 6l12 12M18 6 6 18"/>',
  chevron: '<path d="m9 6 6 6-6 6"/>',
  chevronDown: '<path d="m6 9 6 6 6-6"/>',
  more: '<circle cx="6" cy="12" r="1" fill="currentColor"/><circle cx="12" cy="12" r="1" fill="currentColor"/><circle cx="18" cy="12" r="1" fill="currentColor"/>',
  bold: '<path d="M7 4h6.5a4 4 0 0 1 0 8H7V4Zm0 8h7.5a4 4 0 0 1 0 8H7v-8Z"/>',
  italic: '<path d="M10 4h8M6 20h8M14 4l-4 16"/>',
  heading: '<path d="M6 4v16M18 4v16M6 12h12"/>',
  link: '<path d="M10 13a4.5 4.5 0 0 0 6.4 0l2-2a4.5 4.5 0 0 0-6.4-6.4l-1.2 1.2"/><path d="M14 11a4.5 4.5 0 0 0-6.4 0l-2 2a4.5 4.5 0 0 0 6.4 6.4l1.2-1.2"/>',
  code: '<path d="m8 7-5 5 5 5M16 7l5 5-5 5"/>',
  quote: '<path d="M5 7h5v5H6a4 4 0 0 0 4 4M15 7h5v5h-4a4 4 0 0 0 4 4"/>',
  list: '<path d="M9 6h12M9 12h12M9 18h12"/><circle cx="4.5" cy="6" r="1" fill="currentColor"/><circle cx="4.5" cy="12" r="1" fill="currentColor"/><circle cx="4.5" cy="18" r="1" fill="currentColor"/>',
  table: '<rect x="3" y="5" width="18" height="14" rx="1.5"/><path d="M3 10h18M9 5v14M15 5v14"/>',
  math: '<path d="M5 19c3-1 4.5-2.5 6-8s3-6 6-6l1 2M7 12h7"/>',
  chart: '<path d="M4 20V4M4 20h16"/><path d="m7 16 4-6 3.5 3L20 6"/><circle cx="7" cy="16" r="1.2" fill="currentColor"/><circle cx="20" cy="6" r="1.2" fill="currentColor"/>',
  function: '<path d="M4 20c3-1 4-2.5 6-9s3-7 6-7c1.2 0 2 .4 2.6 1M6 12h9"/>',
  download: '<path d="M12 3v12m0 0 4-4m-4 4-4-4M4 19h16"/>',
  history: '<path d="M4 12a8 8 0 1 0 2.4-5.7M4 4v4h4"/><path d="M12 8v5l3 2"/>',
  outline: '<path d="M4 6h4M4 12h8M4 18h12M20 6h.1M20 12h.1M20 18h.1"/>',
  backlinks: '<path d="M9 14 4 9l5-5M4 9h9a6 6 0 0 1 6 6v4"/>',
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8h.1"/>',
  image: '<rect x="3" y="4" width="18" height="16" rx="2"/><circle cx="8.5" cy="9" r="1.5"/><path d="m4 18 5-5 4 4 3-3 4 4"/>',
  pen: '<path d="m4 20 1.4-5L16 4.4a2 2 0 0 1 2.8 0l.8.8a2 2 0 0 1 0 2.8L9 18.6 4 20Z"/><path d="m14.5 5.8 3.7 3.7"/>',
  panel: '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M9 4v16"/>',
  sort: '<path d="M7 4v16m0 0-3-3m3 3 3-3M17 20V4m0 0-3 3m3-3 3 3"/>',
  check: '<path d="m5 12 4.5 4.5L19 6.5"/>',
  sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M2 12h2M20 12h2M5 5l1.5 1.5M17.5 17.5 19 19M19 5l-1.5 1.5M6.5 17.5 5 19"/>',
  moon: '<path d="M20 14.5A8.5 8.5 0 0 1 9.5 4a8.5 8.5 0 1 0 10.5 10.5Z"/>',
  sidebar: '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M9 4v16M13 9h4M13 13h4"/>',
};

export function icon(name: keyof typeof PATHS | string, size = 16, className = ""): string {
  const path = PATHS[name] ?? PATHS.info;
  return `<svg class="icon ${className}" viewBox="0 0 24 24" width="${size}" height="${size}" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${path}</svg>`;
}
