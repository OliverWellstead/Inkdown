(() => {
  const api = globalThis.InkdownConverters;
  const statusLine = document.getElementById("status");

  if (!api) {
    if (statusLine) statusLine.textContent = "The converter failed to load.";
    return;
  }

  const {
    ACCEPT_ATTRIBUTE,
    OUTPUT_FORMATS,
    SUPPORTED_EXTENSIONS,
    convertFile,
    safeFilename,
  } = api;

  const MAX_FILE_BYTES = 100 * 1024 * 1024;

  const fileInput = document.getElementById("file-input");
  const dropZone = document.getElementById("drop-zone");
  const chooseButton = document.getElementById("choose-button");
  const downloadAllButton = document.getElementById("download-all");
  const clearButton = document.getElementById("clear-button");
  const resultsList = document.getElementById("results");
  const formatSelect = document.getElementById("output-format");
  const targetHint = document.getElementById("target-hint");

  let completed = [];
  let failed = 0;
  let pending = 0;
  let dragDepth = 0;
  const usedFilenames = new Set();

  const targetMeta = (id) => OUTPUT_FORMATS.find((format) => format.id === id) || OUTPUT_FORMATS[0];
  const currentTarget = () => targetMeta(formatSelect?.value || "inkdown");

  fileInput.accept = ACCEPT_ATTRIBUTE;
  fileInput.setAttribute(
    "aria-label",
    `Choose one or more files (${SUPPORTED_EXTENSIONS.length} supported types)`,
  );

  function formatBytes(bytes) {
    if (!Number.isFinite(bytes) || bytes < 0) return "";
    if (bytes < 1024) return `${bytes} B`;
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(bytes < 10 * 1024 ? 1 : 0)} KB`;
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  }

  function uniqueFilename(title, extension) {
    const base = safeFilename(title);
    let candidate = `${base}.${extension}`;
    let counter = 2;
    while (usedFilenames.has(candidate.toLowerCase())) {
      candidate = `${base} (${counter}).${extension}`;
      counter++;
    }
    usedFilenames.add(candidate.toLowerCase());
    return candidate;
  }

  function updateStatus() {
    if (pending > 0) {
      statusLine.textContent = `Converting ${pending} file${pending === 1 ? "" : "s"} to ${currentTarget().label}\u2026`;
      return;
    }
    const parts = [];
    if (completed.length) {
      parts.push(`${completed.length} file${completed.length === 1 ? "" : "s"} ready`);
    }
    if (failed) parts.push(`${failed} could not be converted`);
    statusLine.textContent = parts.length ? `${parts.join(", ")}.` : "";
  }

  function updateToolbar() {
    downloadAllButton.disabled = pending > 0 || completed.length === 0;
    clearButton.hidden = completed.length === 0 && failed === 0 && pending === 0;
    clearButton.disabled = pending > 0;
  }

  function updateTargetHint() {
    if (!targetHint) return;
    targetHint.textContent = `${currentTarget().description} Changing this only affects files you add next.`;
  }

  function makeNames(sourceName, outputName) {
    const names = document.createElement("div");
    names.className = "names";

    const source = document.createElement("span");
    source.className = "source";
    source.textContent = sourceName;

    const arrow = document.createElement("span");
    arrow.className = "arrow";
    arrow.setAttribute("aria-hidden", "true");
    arrow.textContent = "\u2192";

    const output = document.createElement("span");
    output.className = "output";
    output.textContent = outputName;

    names.append(source, arrow, output);
    return names;
  }

  function makePendingRow(file, target) {
    const item = document.createElement("li");
    item.className = "result";
    item.dataset.source = file.name;

    const head = document.createElement("div");
    head.className = "result-head";
    head.append(makeNames(file.name, `Converting to ${target.label}\u2026`));

    const size = document.createElement("span");
    size.className = "badge";
    size.textContent = formatBytes(file.size);

    head.append(size);
    item.append(head);
    return item;
  }

  function makeResultRow(result) {
    const item = document.createElement("li");
    item.className = "result";

    const head = document.createElement("div");
    head.className = "result-head";
    head.append(makeNames(result.sourceName, result.filename));

    const badge = document.createElement("span");
    badge.className = "badge";
    badge.textContent = result.outputLabel;
    badge.title = `.${result.extension}`;

    const actions = document.createElement("div");
    actions.className = "result-actions";

    const download = document.createElement("a");
    download.className = "result-download";
    download.href = result.blobUrl;
    download.download = result.filename;
    download.textContent = "Download";
    download.title = `${formatBytes(result.outputBytes)} .${result.extension} file`;
    actions.append(download);

    head.append(badge, actions);
    item.append(head);

    if (result.warnings?.length) {
      const warnings = document.createElement("ul");
      warnings.className = "warnings";
      for (const message of result.warnings) {
        const warning = document.createElement("li");
        warning.textContent = message;
        warnings.append(warning);
      }
      item.append(warnings);
    }

    if (result.preview !== undefined) {
      const details = document.createElement("details");
      details.className = "preview";
      const summary = document.createElement("summary");
      summary.textContent = "Preview converted text";
      const pre = document.createElement("pre");
      const previewLimit = 6000;
      const preview = String(result.preview || "").trim()
        ? String(result.preview)
        : "(no text content)";
      pre.textContent = preview.slice(0, previewLimit) + (preview.length > previewLimit ? "\n\u2026" : "");
      details.append(summary, pre);
      item.append(details);
    }

    return item;
  }

  function makeErrorRow(file, error) {
    const item = document.createElement("li");
    item.className = "result is-error";

    const head = document.createElement("div");
    head.className = "result-head";
    head.append(makeNames(file.name, "Conversion failed"));

    const badge = document.createElement("span");
    badge.className = "badge";
    badge.textContent = formatBytes(file.size);
    head.append(badge);

    const message = document.createElement("p");
    message.className = "error-message";
    message.textContent = error?.message || "The file could not be read.";

    item.append(head, message);
    return item;
  }

  async function convertOne(file) {
    const target = currentTarget();
    pending++;
    updateStatus();
    updateToolbar();

    const pendingRow = makePendingRow(file, target);
    resultsList.append(pendingRow);

    try {
      if (file.size > MAX_FILE_BYTES) {
        throw new Error("This file is larger than the 100 MB browser limit.");
      }
      const buffer = await file.arrayBuffer();
      const result = await convertFile(file.name, buffer, { target: target.id });
      result.sourceName = file.name;
      result.filename = uniqueFilename(result.title, result.extension);
      result.blobUrl = URL.createObjectURL(new Blob([result.output], { type: result.mimeType }));
      result.outputBytes = new Blob([result.output]).size;
      completed.push(result);
      pendingRow.replaceWith(makeResultRow(result));
    } catch (error) {
      failed++;
      pendingRow.replaceWith(makeErrorRow(file, error));
    } finally {
      pending--;
      updateStatus();
      updateToolbar();
    }
  }

  function handleFiles(fileList) {
    const files = Array.from(fileList || []);
    if (!files.length) return;
    for (const file of files) void convertOne(file);
  }

  function clearAll() {
    if (pending > 0) return;
    for (const result of completed) {
      if (result.blobUrl) URL.revokeObjectURL(result.blobUrl);
    }
    completed = [];
    failed = 0;
    usedFilenames.clear();
    resultsList.replaceChildren();
    statusLine.textContent = "";
    fileInput.value = "";
    updateToolbar();
  }

  function downloadAll() {
    if (!completed.length) return;
    completed.forEach((result, index) => {
      window.setTimeout(() => {
        const anchor = document.createElement("a");
        anchor.href = result.blobUrl;
        anchor.download = result.filename;
        document.body.append(anchor);
        anchor.click();
        anchor.remove();
      }, index * 150);
    });
  }

  chooseButton.addEventListener("click", () => fileInput.click());
  dropZone.addEventListener("click", () => fileInput.click());
  dropZone.addEventListener("keydown", (event) => {
    if (event.key === "Enter" || event.key === " ") {
      event.preventDefault();
      fileInput.click();
    }
  });

  fileInput.addEventListener("change", () => {
    handleFiles(fileInput.files);
    fileInput.value = "";
  });

  dropZone.addEventListener("dragenter", (event) => {
    event.preventDefault();
    dragDepth++;
    dropZone.classList.add("is-dragging");
  });
  dropZone.addEventListener("dragover", (event) => {
    event.preventDefault();
    event.dataTransfer.dropEffect = "copy";
  });
  dropZone.addEventListener("dragleave", (event) => {
    event.preventDefault();
    dragDepth = Math.max(0, dragDepth - 1);
    if (dragDepth === 0) dropZone.classList.remove("is-dragging");
  });
  dropZone.addEventListener("drop", (event) => {
    event.preventDefault();
    dragDepth = 0;
    dropZone.classList.remove("is-dragging");
    handleFiles(event.dataTransfer?.files);
  });

  // Dropping outside the zone should not navigate away from the converter.
  document.addEventListener("dragover", (event) => event.preventDefault());
  document.addEventListener("drop", (event) => event.preventDefault());

  downloadAllButton.addEventListener("click", downloadAll);
  clearButton.addEventListener("click", clearAll);
  formatSelect?.addEventListener("change", updateTargetHint);

  window.addEventListener("pagehide", () => {
    for (const result of completed) {
      if (result.blobUrl) URL.revokeObjectURL(result.blobUrl);
    }
  });

  updateTargetHint();
  updateToolbar();
})();
