// ES-module view of the classic converters.js script. The browser loads
// converters.js directly so converter.html also works from file://; Node tests
// and module consumers import this shim instead.
import "./converters.js";

export const {
  ACCEPT_ATTRIBUTE,
  FORMAT_LABELS,
  OUTPUT_FORMATS,
  SUPPORTED_EXTENSIONS,
  baseName,
  buildHTMLDocument,
  buildInkdownDocument,
  cleanTitle,
  convertFile,
  decodeEntities,
  decodeText,
  escapeHTML,
  extensionOf,
  extractInkdown,
  formatLabel,
  markdownToPlainText,
  normalizeNewlines,
  outputFormatFor,
  safeFilename,
} = globalThis.InkdownConverters;
