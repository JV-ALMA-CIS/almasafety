const ExcelJS = require("exceljs");
const {MAX_XLSX_BYTES, parseGanttXlsx} =
  require("../lib/gantt_xlsx_parser");
const {extractStructuredWorkbook} =
  require("../lib/gantt_extraction_callable");

async function workbookBytes() {
  const workbook = new ExcelJS.Workbook();
  const sheet = workbook.addWorksheet("Roof works");
  sheet.addRow(["Activity", "Start", "Finish"]);
  sheet.addRow(["Remove old roof", "2026-12-07", "2026-12-08"]);
  sheet.getCell("D2").value = {formula: "1+1", result: 2};
  return Buffer.from(await workbook.xlsx.writeBuffer());
}

describe("bounded Gantt workbook parser", () => {
  test("keeps work package, parent category, activity and AHA mapping as " +
    "separate exact columns", async () => {
    const workbook = new ExcelJS.Workbook();
    const sheet = workbook.addWorksheet("Programme");
    sheet.addRow(["Task ID", "Work package", "Activity / task",
      "Parent category", "Start date", "Finish date", "Duration (days)",
      "Predecessor", "AHA reference", "Suggested crew role",
      "Briefing topic", "Milestone / notes"]);
    sheet.addRow(["AHA-06", "WP-03", "Inspection of supporting roof " +
      "structure", "Inspection and verification", "2026-12-10",
    "2026-12-10", 1, "AHA-05", "AHA-06", "Competent inspector",
    "Structural defects", "Inspection hold point"]);
    sheet.addRow(["AHA-07", "WP-04", "Installation of replacement roof " +
      "components", "Roof installation", "2026-12-10", "2026-12-11", 2,
    "AHA-06", "AHA-07", "Roof crew", "Dropped objects", "Release after " +
    "inspection"]);
    const bytes = Buffer.from(await workbook.xlsx.writeBuffer());
    const parsed = await parseGanttXlsx(bytes);
    const activities = extractStructuredWorkbook(parsed);
    expect(activities).toHaveLength(2);
    expect(activities[0]).toMatchObject({taskId: "AHA-06", workPackage:
      "WP-03", parentCategory: "Inspection and verification", activity:
      "Inspection of supporting roof structure", ahaReference: "AHA-06"});
    expect(activities[1]).toMatchObject({taskId: "AHA-07", workPackage:
      "WP-04", parentCategory: "Roof installation", activity:
      "Installation of replacement roof components", ahaReference: "AHA-07"});
  });

  test("preserves worksheet, row and cell values while excluding formulas",
    async () => {
      const parsed = await parseGanttXlsx(await workbookBytes());
      expect(parsed.rows).toContainEqual(expect.objectContaining({
        worksheet: "Roof works",
        row: 2,
        values: expect.arrayContaining([
          {column: "A", value: "Remove old roof"},
          {column: "B", value: "2026-12-07"},
        ]),
        formulaColumns: ["D"],
      }));
      expect(parsed.findings).toContainEqual(expect.objectContaining({
        worksheet: "Roof works", row: 2,
        description: expect.stringContaining("Formula cells were excluded"),
      }));
      expect(JSON.stringify(parsed.rows)).not.toContain("\"value\":\"2\"");
    });

  test("rejects non-workbooks and oversized input before ExcelJS parsing",
    async () => {
      await expect(parseGanttXlsx(Buffer.from("not a workbook")))
        .rejects.toThrow(/ZIP|size/i);
      await expect(parseGanttXlsx(Buffer.alloc(MAX_XLSX_BYTES + 1)))
        .rejects.toThrow(/size/i);
    });
});
