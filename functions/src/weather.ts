/**
 * The day's weather for a site, for the crew's morning safety reminder.
 *
 * PRIVACY: only a TOWN's public coordinates leave the platform — never a
 * site's name, address, project or organization. The town is recognised
 * here, from the location in the site's published Safety Plan.
 *
 * SOURCE: the Google Maps Platform Weather API, called with the function's
 * own identity (no API key). Google restricts storing its forecasts, and a
 * reminder stays in the inbox, so it holds words and advice, never the
 * forecast's figures, and credits Google Maps. No town or no answer: the
 * reminder falls back to "if it is sunny … if it rains …".
 */

import {applicationDefault} from "firebase-admin/app";
import {logger} from "firebase-functions";

/** Towns of Kenya: latitude and longitude, to the nearest tenth. */
const TOWNS: Record<string, [number, number]> = {
  "nairobi": [-1.3, 36.8], "mombasa": [-4.1, 39.7], "kisumu": [-0.1, 34.8],
  "nakuru": [-0.3, 36.1], "eldoret": [0.5, 35.3], "thika": [-1.0, 37.1],
  "ruiru": [-1.1, 37.0], "kiambu": [-1.2, 36.8], "juja": [-1.1, 37.0],
  "limuru": [-1.1, 36.6], "kikuyu": [-1.2, 36.7], "ngong": [-1.4, 36.7],
  "kitengela": [-1.5, 37.0], "athi river": [-1.5, 37.0],
  "mlolongo": [-1.4, 36.9], "syokimau": [-1.4, 36.9],
  "machakos": [-1.5, 37.3], "kajiado": [-1.9, 36.8], "konza": [-1.7, 37.1],
  "naivasha": [-0.7, 36.4], "gilgil": [-0.5, 36.3], "narok": [-1.1, 35.9],
  "bomet": [-0.8, 35.3], "kericho": [-0.4, 35.3], "kisii": [-0.7, 34.8],
  "nyamira": [-0.6, 34.9], "migori": [-1.1, 34.5], "homa bay": [-0.5, 34.5],
  "siaya": [0.1, 34.3], "busia": [0.5, 34.1], "bungoma": [0.6, 34.6],
  "kakamega": [0.3, 34.8], "vihiga": [0.1, 34.7], "kitale": [1.0, 35.0],
  "kapsabet": [0.2, 35.1], "iten": [0.7, 35.5], "kabarnet": [0.5, 35.7],
  "nyeri": [-0.4, 36.9], "karatina": [-0.5, 37.1], "nanyuki": [0.0, 37.1],
  "nyahururu": [0.0, 36.4], "murang'a": [-0.7, 37.2],
  "kerugoya": [-0.5, 37.3], "embu": [-0.5, 37.5], "meru": [0.0, 37.6],
  "chuka": [-0.3, 37.6], "isiolo": [0.4, 37.6], "maralal": [1.1, 36.7],
  "marsabit": [2.3, 38.0], "moyale": [3.5, 39.1], "lodwar": [3.1, 35.6],
  "kitui": [-1.4, 38.0], "mwingi": [-0.9, 38.1], "wote": [-1.8, 37.6],
  "garissa": [-0.5, 39.6], "wajir": [1.7, 40.1], "mandera": [3.9, 41.9],
  "voi": [-3.4, 38.6], "kilifi": [-3.6, 39.8], "malindi": [-3.2, 40.1],
  "lamu": [-2.3, 40.9], "ukunda": [-4.3, 39.6], "diani": [-4.3, 39.6],
  "kwale": [-4.2, 39.5],
};

const URL = "https://weather.googleapis.com/v1/forecast/hours:lookup";
const TIMEOUT_MS = 8000;

/** The crew's working hours, in Nairobi time. */
const FIRST_HOUR = 6;
const LAST_HOUR = 18;

/** The chance of a thunderstorm from which the crew is told, percent. */
const THUNDER_PERCENT = 40;

/** One working day's weather. */
export interface DayWeather {
  maxTemperature: number;
  rainMm: number;
  thunder: boolean;
  /** Kilometres per hour. */
  maxWind: number;
  maxUv: number;
  /** Average cloud cover, percent. */
  cloud: number;
}

/**
 * The town named in a site's location text, if it is one of ours.
 *
 * @param {unknown} location the site's location.
 * @return {string | null} the town.
 */
export function townOf(location: unknown): string | null {
  if (typeof location !== "string") return null;
  const text = ` ${location.toLowerCase().replace(/[^a-z']+/g, " ")} `;
  // The LAST town named: an address ends with its town ("Mombasa Road,
  // Nairobi").
  let found: string | null = null;
  let at = -1;
  for (const town of Object.keys(TOWNS)) {
    const index = text.lastIndexOf(` ${town} `);
    if (index > at) {
      at = index;
      found = town;
    }
  }
  return found;
}

type Fetcher = (url: string) => Promise<unknown>;

const liveFetch: Fetcher = async (url) => {
  // Local test runs never reach the real service.
  if (process.env.FIRESTORE_EMULATOR_HOST) throw new Error("Emulator");
  const {access_token: token} = await applicationDefault().getAccessToken();
  const response = await fetch(url, {
    headers: {Authorization: `Bearer ${token}`},
    signal: AbortSignal.timeout(TIMEOUT_MS)});
  if (!response.ok) throw new Error(`Weather service: ${response.status}`);
  return response.json();
};

let fetcher: Fetcher = liveFetch;

/**
 * Replaces the weather service in tests; null restores it.
 *
 * @param {Fetcher | null} value the stand-in.
 */
export function setWeatherFetchForTesting(value: Fetcher | null): void {
  fetcher = value ?? liveFetch;
}

/**
 * One day's working hours from a Google hourly forecast (metric units).
 *
 * @param {unknown} raw the service's answer.
 * @param {string} day yyyy-MM-dd in Nairobi.
 * @return {DayWeather | null} the weather, or null when the day is missing.
 */
export function dayWeather(raw: unknown, day: string): DayWeather | null {
  const all = (raw as {forecastHours?: unknown})?.forecastHours;
  if (!Array.isArray(all)) return null;
  const hours = all.filter((h) => {
    const local = new Date(
      new Date(h?.interval?.startTime).getTime() + 3 * 3600000);
    if (Number.isNaN(local.getTime())) return false;
    const hour = local.getUTCHours();
    return local.toISOString().slice(0, 10) === day &&
      hour >= FIRST_HOUR && hour < LAST_HOUR;
  });
  const numbers = (read: (h: typeof hours[number]) => unknown) =>
    hours.map(read).filter((n): n is number => typeof n === "number");
  const temperatures = numbers((h) => h.temperature?.degrees);
  if (temperatures.length === 0) return null;
  const clouds = numbers((h) => h.cloudCover);
  return {
    maxTemperature: Math.round(Math.max(...temperatures)),
    rainMm: numbers((h) => h.precipitation?.qpf?.quantity)
      .reduce((a, b) => a + b, 0),
    thunder: Math.max(0, ...numbers((h) => h.thunderstormProbability)) >=
      THUNDER_PERCENT,
    maxWind: Math.max(0, ...numbers((h) => h.wind?.speed?.value)),
    maxUv: Math.max(0, ...numbers((h) => h.uvIndex)),
    cloud: clouds.length === 0 ? 100 :
      clouds.reduce((a, b) => a + b, 0) / clouds.length,
  };
}

/** The reminder's weather lines when the weather is not known. */
export const UNKNOWN_WEATHER_LINES: readonly string[] = [
  "Drink water often. If it is sunny, wear a hat and sunscreen.",
  "If it rains, watch for slippery ground. Stop work at height in " +
    "lightning or strong wind.",
];

/**
 * What the crew should do about the day's weather.
 *
 * @param {DayWeather | null} w the weather, or null when it is not known.
 * @param {string} [town] where the forecast is for.
 * @param {string} [when] "Today" or "Tomorrow".
 * @return {string[]} one line per thing to do.
 */
export function weatherLines(
  w: DayWeather | null, town = "", when = "Today",
): string[] {
  if (!w) return [...UNKNOWN_WEATHER_LINES];
  const wet = w.rainMm >= 1;
  const sunny = w.cloud < 60 && w.maxUv >= 3;
  const name = town.replace(/(^|\s)\S/g, (c) => c.toUpperCase());
  return [
    `${when}${name ? ` in ${name}` : ""}: ${sunny ? "sunny" : "cloudy"}` +
      `${wet ? ", with rain" : ""} (weather: Google Maps).`,
    sunny ? "Wear a hat and sunscreen, and drink water often." :
      "Drink water often, even when it is cloudy.",
    ...(w.maxTemperature >= 32 ?
      ["It will be hot: take short breaks in the shade."] : []),
    ...(wet ? ["Rain is expected: watch for slippery ground and cover " +
      "electrical tools."] : []),
    ...(w.thunder ? ["Thunderstorms are possible: stop work at height and " +
      "lifting, and take shelter."] : []),
    // Ask before climbing; the plan's own wind limits still apply.
    ...(w.maxWind >= 36 ? ["Strong wind is expected: ask your Foreman " +
      "before any work at height or lifting."] : []),
  ];
}

/**
 * The weather lines for a site on a day. Never throws.
 *
 * @param {unknown} location the site's location text.
 * @param {string} day yyyy-MM-dd.
 * @param {Map<string, Promise<DayWeather | null>>} cache one request per
 * town and run.
 * @param {string} [when] "Today" or "Tomorrow".
 * @return {Promise<string[]>} the lines.
 */
export async function siteWeatherLines(
  location: unknown, day: string,
  cache: Map<string, Promise<DayWeather | null>>, when = "Today",
): Promise<string[]> {
  const town = townOf(location);
  if (!town) return weatherLines(null);
  let weather = cache.get(town);
  if (!weather) {
    const [lat, lon] = TOWNS[town];
    weather = fetcher(`${URL}?location.latitude=${lat}` +
      `&location.longitude=${lon}&hours=24`)
      .then((raw) => dayWeather(raw, day))
      .catch((error) => {
        logger.warn("Weather is not available", {error: String(error)});
        return null;
      });
    cache.set(town, weather);
  }
  return weatherLines(await weather, town, when);
}

/** A storm warning looks this many hours ahead. */
const STORM_HOURS = 3;

/** The chance of a thunderstorm from which a site is warned, percent. */
const STORM_PERCENT = 60;

/**
 * Whether hail or a likely thunderstorm is forecast in the next hours.
 *
 * @param {unknown} raw the service's hourly answer.
 * @return {boolean} true when the site should be warned.
 */
export function stormIn(raw: unknown): boolean {
  const all = (raw as {forecastHours?: unknown})?.forecastHours;
  return Array.isArray(all) && all.slice(0, STORM_HOURS).some((h) =>
    Number(h?.thunderstormProbability ?? 0) >= STORM_PERCENT ||
    /HAIL|HEAVY_THUNDERSTORM/.test(String(h?.weatherCondition?.type ?? "")));
}

/**
 * Whether a storm is expected soon at a site. Never throws: with no known
 * town or no answer it is false, and nobody is warned by the app.
 *
 * @param {unknown} location the site's location text.
 * @param {Map<string, Promise<boolean>>} cache one request per town and run.
 * @return {Promise<boolean>} true when the site should be warned.
 */
export async function stormSoon(
  location: unknown, cache: Map<string, Promise<boolean>>,
): Promise<boolean> {
  const town = townOf(location);
  if (!town) return false;
  let storm = cache.get(town);
  if (!storm) {
    const [lat, lon] = TOWNS[town];
    storm = fetcher(`${URL}?location.latitude=${lat}` +
      `&location.longitude=${lon}&hours=${STORM_HOURS}`)
      .then(stormIn)
      .catch((error) => {
        logger.warn("The storm check could not run", {error: String(error)});
        return false;
      });
    cache.set(town, storm);
  }
  return storm;
}
