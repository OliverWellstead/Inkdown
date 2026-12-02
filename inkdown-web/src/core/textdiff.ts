// Ported from InkdownCore/TextDiff.swift. Line-based LCS diff used by version
// history, capped so a huge note cannot allocate a quadratic table.

export type DiffLineKind = "equal" | "added" | "removed";

export interface DiffLine {
  id: number;
  kind: DiffLineKind;
  text: string;
}

export const MAXIMUM_DIFF_LINES = 1500;

export function diffLines(oldText: string, newText: string): DiffLine[] {
  let oldLines = oldText.split("\n");
  let newLines = newText.split("\n");
  const truncated = oldLines.length > MAXIMUM_DIFF_LINES || newLines.length > MAXIMUM_DIFF_LINES;
  if (oldLines.length > MAXIMUM_DIFF_LINES) oldLines = oldLines.slice(0, MAXIMUM_DIFF_LINES);
  if (newLines.length > MAXIMUM_DIFF_LINES) newLines = newLines.slice(0, MAXIMUM_DIFF_LINES);

  const rows = oldLines.length;
  const columns = newLines.length;
  const table = Array.from({ length: rows + 1 }, () => new Uint16Array(columns + 1));
  for (let row = rows - 1; row >= 0; row -= 1) {
    for (let column = columns - 1; column >= 0; column -= 1) {
      table[row][column] =
        oldLines[row] === newLines[column]
          ? table[row + 1][column + 1] + 1
          : Math.max(table[row + 1][column], table[row][column + 1]);
    }
  }

  const output: DiffLine[] = [];
  let row = 0;
  let column = 0;
  let id = 0;
  while (row < rows && column < columns) {
    if (oldLines[row] === newLines[column]) {
      output.push({ id: id++, kind: "equal", text: oldLines[row] });
      row += 1;
      column += 1;
    } else if (table[row + 1][column] >= table[row][column + 1]) {
      output.push({ id: id++, kind: "removed", text: oldLines[row] });
      row += 1;
    } else {
      output.push({ id: id++, kind: "added", text: newLines[column] });
      column += 1;
    }
  }
  while (row < rows) {
    output.push({ id: id++, kind: "removed", text: oldLines[row] });
    row += 1;
  }
  while (column < columns) {
    output.push({ id: id++, kind: "added", text: newLines[column] });
    column += 1;
  }
  if (truncated) {
    output.push({ id: id++, kind: "equal", text: `… comparison limited to the first ${MAXIMUM_DIFF_LINES} lines` });
  }
  return output;
}

export function diffSummary(lines: DiffLine[]): { added: number; removed: number } {
  return {
    added: lines.filter((line) => line.kind === "added").length,
    removed: lines.filter((line) => line.kind === "removed").length,
  };
}
