/**
 * What of a Safety Plan is meant for the people doing the work.
 *
 * A plan document also describes how the paperwork is run: who uploads the
 * plan, who reviews and publishes it, and its own section headings. Those
 * lines can end up among the plan's hazards and controls. The plan record
 * keeps them, and the Site Manager and Safety Officer still see them there,
 * but crews and their Foremen are never shown them.
 *
 * The patterns are deliberately narrow and name only that paperwork: a line
 * that may be a real safety instruction is always shown. Text is left out
 * whole or shown as written, never reworded.
 */

/** Lines about preparing, approving or publishing the plan itself. */
const PAPERWORK = [
  /\bgemini\b/i,
  /\bgantt\b/i,
  /\bverified package\b/i,
  /\bdemonstration package\b/i,
  /\beligible (proposals|information)\b/i,
  /\bresponsible role: admin\b/i,
  /^admin\b/i,
  /\breview(s)? hazards, controls, risk ratings\b/i,
  /\breviews hazards and controls\b.*\breturns deficiencies\b/i,
];

/** A section title of the document, recorded as if it were a hazard. */
const HEADING = new RegExp("^(\\d+(\\.\\d+)*\\.?\\s*)?(" + [
  "general controls",
  "personal protective equipment",
  "roles and responsibilities",
  "stop[- ]work, consultation and change control",
  "review, verification and publication( workflow)?",
].join("|") + ")\\.?$", "i");

/**
 * Whether [text] is for the crew.
 *
 * @param {string} text one line of the plan.
 * @return {boolean} false for paperwork and section titles.
 */
export function isForCrew(text: string): boolean {
  const line = text.trim();
  return line.length > 0 && !HEADING.test(line) &&
    !PAPERWORK.some((pattern) => pattern.test(line));
}

/**
 * The lines of [texts] that are for the crew, each once.
 *
 * @param {string[]} texts lines of the plan.
 * @return {string[]} the lines to show, in order.
 */
export function crewLines(texts: readonly string[]): string[] {
  const seen = new Set<string>();
  return texts.map((t) => t.trim()).filter((t) => {
    const key = t.toLowerCase();
    if (!isForCrew(t) || seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

/**
 * The hazards or controls of [items] that are for the crew.
 *
 * @param {object[]} items plan items with a description.
 * @return {object[]} those to show, in order.
 */
export function crewItems<T extends {description?: unknown}>(
  items: readonly T[]): T[] {
  return items.filter((item) => isForCrew(String(item.description ?? "")));
}
