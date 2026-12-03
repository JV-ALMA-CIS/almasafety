/**
 * Open-vocabulary construction work types used for cross-project learning.
 *
 * Values are classifications, not safety controls. Unknown specialties are
 * retained as normalized keys so the taxonomy can grow without schema edits.
 */

type Fields = Record<string, unknown> | undefined;

const aliases: Readonly<Record<string, string>> = {
  "roof work": "roofing",
  "roof works": "roofing",
  "roofing work": "roofing",
  "roofing works": "roofing",
  "roof installation": "roofing",
  "roof sheet installation": "roofing",
  "concreting": "concrete",
  "concrete work": "concrete",
  "concrete works": "concrete",
  "excavation": "earthworks",
  "excavations": "earthworks",
  "earthwork": "earthworks",
  "earth works": "earthworks",
  "electrical work": "electrical",
  "electrical works": "electrical",
  "plumbing work": "plumbing",
  "plumbing works": "plumbing",
  "brick laying": "masonry",
  "bricklaying": "masonry",
  "steel fixing": "steelwork",
  "structural steel": "steelwork",
  "road works": "roadworks",
  "road work": "roadworks",
};

const generic = new Set([
  "construction",
  "construction work",
  "construction works",
  "general",
  "general work",
  "general works",
  "miscellaneous",
  "other",
  "unspecified",
]);

/**
 * Normalizes a label and folds known aliases into their canonical phrase.
 *
 * @param {string} value the label.
 * @return {string} the normalized phrase, or an empty string if generic.
 */
function canonicalPhrase(value: string): string {
  const phrase = value
    .normalize("NFKC")
    .toLowerCase()
    .replace(/&/g, " and ")
    .replace(/[^a-z0-9]+/g, " ")
    .trim()
    .replace(/\s+/g, " ");
  if (!phrase || generic.has(phrase)) return "";
  const canonical = aliases[phrase] ?? phrase;
  return canonical.replace(/\s+/g, "-");
}

/**
 * Normalizes one label to a stable, open-vocabulary key.
 *
 * @param {unknown} value the source label.
 * @return {string | null} the key, or null when the value is unusable.
 */
export function workTypeKey(value: unknown): string | null {
  if (typeof value !== "string" || value.trim().length > 100) return null;
  return canonicalPhrase(value) || null;
}

/**
 * Parses the multiline/comma-separated work-type field into unique keys.
 *
 * @param {unknown} value the source field.
 * @return {string[]} unique normalized keys.
 */
export function parseWorkTypeKeys(value: unknown): string[] {
  if (typeof value !== "string") return [];
  return Array.from(new Set(value.split(/[\n,;|]+/)
    .map(workTypeKey)
    .filter((key): key is string => key !== null))).sort();
}

/**
 * Returns an activity's matching keys, preferring its specific labels over
 * the broader work-package trade. Legacy plans continue to use `trade`.
 *
 * @param {Fields} activity the activity fields.
 * @param {Fields} workPackage the parent work-package fields.
 * @return {string[]} normalized matching keys.
 */
export function activityWorkTypeKeys(
  activity: Fields,
  workPackage: Fields
): string[] {
  const activityKeys = parseWorkTypeKeys(activity?.workTypes);
  if (activityKeys.length > 0) return activityKeys;
  const packageKeys = parseWorkTypeKeys(workPackage?.workTypes);
  if (packageKeys.length > 0) return packageKeys;
  const trade = workTypeKey(workPackage?.trade);
  return trade ? [trade] : [];
}

/**
 * Reads work-type keys from a video brief, including pre-taxonomy versions.
 *
 * @param {unknown} activities the brief's activities.
 * @return {string[]} normalized matching keys.
 */
export function workTypeKeysFromBrief(activities: unknown): string[] {
  if (!Array.isArray(activities)) return [];
  const keys = new Set<string>();
  for (const raw of activities) {
    if (!raw || typeof raw !== "object") continue;
    const activity = raw as Record<string, unknown>;
    const keysInBrief = Array.isArray(activity.workTypeKeys) ?
      activity.workTypeKeys.map(workTypeKey)
        .filter((key): key is string => key !== null) :
      activityWorkTypeKeys(
        {workTypes: activity.workTypes},
        {trade: activity.trade, workTypes: activity.packageWorkTypes}
      );
    keysInBrief.forEach((key) => keys.add(key));
  }
  return Array.from(keys).sort();
}

/**
 * Whether two sets share a specific, normalized work type.
 *
 * @param {string[]} left the first set.
 * @param {string[]} right the second set.
 * @return {boolean} whether a specific key is shared.
 */
export function sharesWorkType(
  left: readonly string[],
  right: readonly string[]
): boolean {
  const keys = new Set(left);
  return right.some((key) => keys.has(key));
}
