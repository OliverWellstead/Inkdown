// ES-module view of the classic converters.js script. The browser loads
// converters.js directly so index.html also works from file://; Node tests and
// module consumers import this shim instead.
import "./converters.js";

export const {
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
} = globalThis.InkdownConverters;
