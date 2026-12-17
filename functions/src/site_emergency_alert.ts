/**
 * EMERGENCY (user, 2026-12-16): fire, a collapse, burst water, a storm, an
 * electrical danger. Anyone on site raises one; everyone on the site is told
 * at once, at any hour. It is recorded as a Stop Work for the whole site, so
 * the headcount and the Safety Officer's all-clear are the existing ones.
 *
 * The instructions are short fixed texts in English and Kiswahili, so that
 * everyone can read them on a locked screen whatever their app language.
 * They are general: the site's own emergency plan always comes first.
 */

/** What each emergency is called, and what to do at once. */
const KINDS = {
  fire: {
    en: "FIRE", sw: "MOTO",
    doEn: "Leave now by the safe way out. Do not go back for tools.",
    doSw: "Ondoka sasa kwa njia salama. Usirudi kuchukua vifaa.",
    assemble: true,
  },
  collapse: {
    en: "FALLING ROOF OR STRUCTURE", sw: "PAA AU JENGO LINAANGUKA",
    doEn: "Move away from the building or scaffold. Do not go near or " +
      "under it.",
    doSw: "Ondoka karibu na jengo au jukwaa. Usikaribie wala kupita chini " +
      "yake.",
    assemble: true,
  },
  water: {
    en: "BURST WATER OR FLOOD", sw: "MAJI YAMEPASUKA AU MAFURIKO",
    doEn: "Keep away from the water and from anything electrical.",
    doSw: "Kaa mbali na maji na kitu chochote cha umeme.",
    assemble: true,
  },
  storm: {
    en: "STORM OR HAIL", sw: "DHORUBA AU MVUA YA MAWE",
    doEn: "Come down from heights, stop lifting and take shelter in a " +
      "strong building.",
    doSw: "Shuka kutoka juu, acha kuinua mizigo na ujikinge ndani ya jengo " +
      "imara.",
    assemble: false,
  },
  electrical: {
    en: "ELECTRICAL DANGER", sw: "HATARI YA UMEME",
    doEn: "Do not touch anything or anyone in contact with electricity. " +
      "Keep everyone away until the power is off.",
    doSw: "Usiguse kitu au mtu aliyeshikwa na umeme. Watu wote wakae mbali " +
      "hadi umeme uzimwe.",
    assemble: false,
  },
  other: {
    en: "DANGER", sw: "HATARI",
    doEn: "Stop work and move to a safe place now.",
    doSw: "Acha kazi na uende mahali salama sasa.",
    assemble: true,
  },
} as const;

export type EmergencyKind = keyof typeof KINDS;

/** Every kind of emergency, in the order the app shows them. */
export const EMERGENCY_KINDS = Object.keys(KINDS) as EmergencyKind[];

/** The same kind raised again within this time is the same emergency. */
export const SAME_EMERGENCY_MS = 30 * 60 * 1000;

/** A phone with no signal sends later: from here the alert says so. */
const LATE_MS = 5 * 60 * 1000;

/**
 * The emergency's plain name, stored as the stop's description when the
 * person raising it adds no details.
 *
 * @param {EmergencyKind} kind the emergency.
 * @return {string} e.g. "FIRE".
 */
export function emergencyName(kind: EmergencyKind): string {
  return KINDS[kind].en;
}

/**
 * The alert everyone on the site gets.
 *
 * @param {object} e the emergency.
 * @param {EmergencyKind} e.kind what it is.
 * @param {string} e.site the site's name.
 * @param {string | null} e.details what the person raising it wrote.
 * @param {string | null} e.location where on site.
 * @param {string | null} e.assemblyPoint the site's assembly point.
 * @param {string | null} e.by who raised it.
 * @param {Date | null} e.raisedAt when, by that person's phone.
 * @param {string} e.timeZone the site's time zone.
 * @param {Date} e.now the time now.
 * @return {object} the title and message.
 */
export function emergencyAlert(e: {
  kind: EmergencyKind; site: string; details: string | null;
  location: string | null; assemblyPoint: string | null; by: string | null;
  raisedAt: Date | null; timeZone: string; now: Date;
}): {title: string; message: string} {
  const k = KINDS[e.kind];
  // A late alert still goes to everyone: a wrong phone clock must never
  // keep a real emergency from the crew.
  const late = e.raisedAt !== null &&
    e.now.getTime() - e.raisedAt.getTime() > LATE_MS ?
    e.raisedAt.toLocaleTimeString("en-GB",
      {timeZone: e.timeZone, hour: "2-digit", minute: "2-digit"}) : null;
  const point = e.assemblyPoint ? `: ${e.assemblyPoint}` : "";
  const what = [e.location, e.details].filter(Boolean).join(" - ");
  return {
    title: `EMERGENCY / DHARURA: ${k.en} / ${k.sw} - ${e.site}`.slice(0, 140),
    message: [
      ...(late ? [`Raised at ${late}, sent late (no signal). / Ilitolewa ` +
        `saa ${late}, imechelewa kutumwa.`] : []),
      k.doEn + (k.assemble ? ` Go to the assembly point${point}.` : ""),
      k.doSw + (k.assemble ? ` Nenda mahali pa kukusanyika${point}.` : ""),
      ...(what ? [what.slice(0, 300)] : []),
      `Foremen: count your crew and record it in the app.${
        e.by ? ` Raised by ${e.by}.` : ""}`,
    ].join("\n"),
  };
}
