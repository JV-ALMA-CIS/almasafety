/**
 * Bounded, read-only parsing of .xlsx Gantt sheets. Formulas are never
 * evaluated or accepted as authoritative schedule values.
 */
import ExcelJS from "exceljs";
import {inflateRawSync} from "node:zlib";

export const MAX_XLSX_BYTES = 50 * 1024 * 1024;
const MAX_ZIP_ENTRIES = 256;
const MAX_EXPANDED_BYTES = 40 * 1024 * 1024;
const MAX_ENTRY_BYTES = 12 * 1024 * 1024;
const MAX_SHEETS = 20;
const MAX_ROWS = 20000;
const MAX_COLUMNS = 50;
const MAX_CELLS = 100000;

export interface GanttSheetRow {
  worksheet: string;
  row: number;
  values: Array<{column: string; value: string}>;
  formulaColumns: string[];
}

export interface ParsedGanttWorkbook {
  rows: GanttSheetRow[];
  findings: Array<{description: string; worksheet?: string; row?: number}>;
}

/** Validates ZIP entries and rejects external, macro or oversized content.
 * @param {Buffer} bytes the source workbook.
 */
function zipStructure(bytes: Buffer): void {
  if (bytes.length < 22 || bytes.length > MAX_XLSX_BYTES) {
    throw new Error("Workbook size is outside the supported limit.");
  }
  let eocd = -1;
  const floor = Math.max(0, bytes.length - 65557);
  for (let i = bytes.length - 22; i >= floor; i--) {
    if (bytes.readUInt32LE(i) === 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0 || bytes.readUInt16LE(eocd + 4) !== 0 ||
    bytes.readUInt16LE(eocd + 6) !== 0) {
    throw new Error("Workbook ZIP directory is invalid or multi-disk.");
  }
  const count = bytes.readUInt16LE(eocd + 10);
  const directorySize = bytes.readUInt32LE(eocd + 12);
  const directoryOffset = bytes.readUInt32LE(eocd + 16);
  if (count < 1 || count > MAX_ZIP_ENTRIES || count === 0xffff ||
    directorySize === 0xffffffff || directoryOffset === 0xffffffff ||
    directoryOffset + directorySize > eocd) {
    throw new Error("Workbook ZIP directory exceeds supported limits.");
  }
  const names = new Set<string>();
  let totalExpanded = 0;
  let cursor = directoryOffset;
  for (let i = 0; i < count; i++) {
    if (cursor + 46 > directoryOffset + directorySize ||
      bytes.readUInt32LE(cursor) !== 0x02014b50) {
      throw new Error("Workbook ZIP entry is malformed.");
    }
    const flags = bytes.readUInt16LE(cursor + 8);
    const method = bytes.readUInt16LE(cursor + 10);
    const compressed = bytes.readUInt32LE(cursor + 20);
    const expanded = bytes.readUInt32LE(cursor + 24);
    const nameLength = bytes.readUInt16LE(cursor + 28);
    const extraLength = bytes.readUInt16LE(cursor + 30);
    const commentLength = bytes.readUInt16LE(cursor + 32);
    const localOffset = bytes.readUInt32LE(cursor + 42);
    const next = cursor + 46 + nameLength + extraLength + commentLength;
    if (next > directoryOffset + directorySize ||
      (flags & (1 | 0x40 | 0x2000)) !== 0 ||
      (method !== 0 && method !== 8) || expanded > MAX_ENTRY_BYTES ||
      compressed === 0xffffffff || expanded === 0xffffffff ||
      localOffset + 30 > directoryOffset) {
      throw new Error("Workbook contains an unsupported or oversized " +
        "ZIP entry.");
    }
    const name = bytes.toString("utf8", cursor + 46,
      cursor + 46 + nameLength).replace(/\\/g, "/");
    const unsupportedName =
      /(?:vbaProject|externalLinks|embeddings|activex|connections)/i
        .test(name);
    if (!name || name.startsWith("/") || name.split("/").includes("..") ||
      names.has(name) || unsupportedName) {
      throw new Error("Workbook contains duplicate or unsupported package " +
        "content.");
    }
    names.add(name);
    totalExpanded += expanded;
    if (totalExpanded > MAX_EXPANDED_BYTES ||
      (compressed === 0 ? expanded > 0 : expanded / compressed > 100)) {
      throw new Error("Workbook expands beyond the supported safety limits.");
    }
    if (bytes.readUInt32LE(localOffset) !== 0x04034b50) {
      throw new Error("Workbook ZIP entry header is malformed.");
    }
    const localFlags = bytes.readUInt16LE(localOffset + 6);
    const localMethod = bytes.readUInt16LE(localOffset + 8);
    const localNameLength = bytes.readUInt16LE(localOffset + 26);
    const localExtraLength = bytes.readUInt16LE(localOffset + 28);
    const dataStart = localOffset + 30 + localNameLength + localExtraLength;
    const dataEnd = dataStart + compressed;
    const localName = bytes.toString("utf8", localOffset + 30,
      localOffset + 30 + localNameLength).replace(/\\/g, "/");
    const dataDescriptor = (flags & 8) !== 0;
    if (dataEnd > directoryOffset || localName !== name ||
      localMethod !== method || localFlags !== flags ||
      (localFlags & (1 | 0x40 | 0x2000)) !== 0 ||
      (!dataDescriptor && (
        bytes.readUInt32LE(localOffset + 18) !== compressed ||
        bytes.readUInt32LE(localOffset + 22) !== expanded))) {
      throw new Error("Workbook ZIP entry header does not match " +
        "its directory.");
    }
    if (name.endsWith(".xml") || name.endsWith(".rels")) {
      const packed = bytes.subarray(dataStart, dataEnd);
      const xml = method === 0 ? packed : inflateRawSync(packed,
        {maxOutputLength: MAX_ENTRY_BYTES}).subarray(0, MAX_ENTRY_BYTES);
      const relation = xml.toString("utf8");
      if (/<!DOCTYPE|<!ENTITY/i.test(relation) ||
        (name.endsWith(".rels") &&
          /TargetMode\s*=\s*["']External["']/i.test(relation))) {
        throw new Error("Workbook external relationships are not supported.");
      }
    }
    cursor = next;
  }
  if (!names.has("[Content_Types].xml") ||
    !names.has("xl/workbook.xml")) {
    throw new Error("File is not a supported Excel workbook.");
  }
}

/** Converts a one-based column index to Excel column letters.
 * @param {number} column the one-based index.
 * @return {string} the Excel column name.
 */
function columnName(column: number): string {
  let n = column;
  let out = "";
  while (n > 0) {
    n--;
    out = String.fromCharCode(65 + n % 26) + out;
    n = Math.floor(n / 26);
  }
  return out;
}

/** Converts a stored, non-formula cell value to bounded display text.
 * @param {ExcelJS.CellValue} value the stored cell value.
 * @return {string} the bounded text.
 */
function display(value: ExcelJS.CellValue): string {
  if (value === null || value === undefined) return "";
  if (value instanceof Date) return value.toISOString().slice(0, 10);
  if (typeof value === "string" || typeof value === "number" ||
    typeof value === "boolean") return String(value).slice(0, 1000);
  if (Array.isArray(value)) {
    return value.map((part) => display(part as ExcelJS.CellValue))
      .join(" ").slice(0, 1000);
  }
  if (typeof value === "object" && "text" in value &&
    typeof value.text === "string") return value.text.slice(0, 1000);
  return "";
}

/** Parses worksheet values and returns exact sheet/row/column references.
 * @param {Buffer} bytes the workbook bytes.
 * @return {Promise<ParsedGanttWorkbook>} the bounded worksheet rows.
 */
export async function parseGanttXlsx(
  bytes: Buffer
): Promise<ParsedGanttWorkbook> {
  zipStructure(bytes);
  const workbook = new ExcelJS.Workbook();
  // ExcelJS throws when a worksheet contains a table relationship whose
  // definition is missing or unsupported. Table metadata is not needed to
  // read the source grid, so discard only orphaned table references before
  // ExcelJS hydrates its workbook model.
  const workbookModel = Object.getOwnPropertyDescriptor(
    Object.getPrototypeOf(workbook), "model"
  );
  if (!workbookModel?.set) {
    throw new Error("The Excel workbook reader is unavailable.");
  }
  Object.defineProperty(workbook, "model", {
    configurable: true,
    get: () => workbookModel.get?.call(workbook),
    set: (value: {worksheets?: unknown[]}) => {
      for (const sheet of value.worksheets ?? []) {
        if (!sheet || typeof sheet !== "object") continue;
        const sheetModel = sheet as {tables?: unknown[]};
        sheetModel.tables = (sheetModel.tables ?? []).filter(
          (table) => table !== null && typeof table === "object"
        );
      }
      workbookModel.set?.call(workbook, value);
    },
  });
  await workbook.xlsx.load(Buffer.from(bytes) as never,
    {ignoreNodes: ["calcChain"]});
  if (workbook.worksheets.length < 1 ||
    workbook.worksheets.length > MAX_SHEETS) {
    throw new Error("Workbook must contain between 1 and 20 worksheets.");
  }
  const rows: GanttSheetRow[] = [];
  const findings: ParsedGanttWorkbook["findings"] = [];
  let visited = 0;
  for (const sheet of workbook.worksheets) {
    if (sheet.rowCount > MAX_ROWS || sheet.columnCount > MAX_COLUMNS) {
      throw new Error(`Worksheet ${sheet.name} exceeds row or column limits.`);
    }
    for (let r = 1; r <= sheet.rowCount; r++) {
      const row = sheet.getRow(r);
      const values: GanttSheetRow["values"] = [];
      const formulaColumns: string[] = [];
      for (let c = 1; c <= sheet.columnCount; c++) {
        visited++;
        if (visited > MAX_CELLS) {
          throw new Error("Workbook contains too many cells to process " +
            "safely.");
        }
        const cell = row.getCell(c);
        const raw = cell.value;
        if (raw && typeof raw === "object" && "formula" in raw) {
          formulaColumns.push(columnName(c));
          continue;
        }
        const value = display(raw);
        if (value) values.push({column: columnName(c), value});
      }
      if (values.length || formulaColumns.length) {
        rows.push({worksheet: sheet.name.slice(0, 100), row: r,
          values, formulaColumns});
      }
      if (formulaColumns.length) {
        findings.push({description:
          "Formula cells were excluded from authoritative values: " +
            formulaColumns.join(", "), worksheet: sheet.name.slice(0, 100),
        row: r});
      }
    }
  }
  return {rows, findings};
}
