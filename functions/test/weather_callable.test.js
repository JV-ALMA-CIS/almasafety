/** The crew reminder's weather: which town, what day, what to do. */
const w = require("../lib/weather");

const DAY = "2026-12-16";
const hour = (startTime, values = {}) => ({interval: {startTime},
  temperature: {degrees: values.temperature ?? 24},
  cloudCover: values.cloud ?? 90, uvIndex: values.uv ?? 2,
  wind: {speed: {value: values.wind ?? 10}},
  precipitation: {qpf: {quantity: values.rain ?? 0}},
  thunderstormProbability: values.thunder ?? 0});
const forecast = (...forecastHours) => ({forecastHours});

afterEach(() => w.setWeatherFetchForTesting(null));

describe("the day's weather", () => {
  test("the town is the last one the location names", () => {
    expect(w.townOf("Plot 4, Mombasa Road, Nairobi")).toBe("nairobi");
    expect(w.townOf("ATHI RIVER")).toBe("athi river");
    expect(w.townOf("Homa Bay town")).toBe("homa bay");
    expect(w.townOf("Embulbul")).toBeNull();
    expect(w.townOf(null)).toBeNull();
  });

  test("only the working hours of the day count, in Nairobi time", () => {
    const day = w.dayWeather(forecast(
      hour("2026-12-16T02:00:00Z", {temperature: 40}), // 05:00
      hour("2026-12-16T09:00:00Z", {temperature: 29.6,
        cloud: 10, uv: 11, rain: 0.4, thunder: 50}),
      hour("2026-12-16T15:00:00Z", {temperature: 41}), // 18:00
      hour("2026-12-17T09:00:00Z", {temperature: 42})), DAY);
    expect(day).toMatchObject({maxTemperature: 30, rainMm: 0.4, maxUv: 11,
      thunder: true, maxWind: 10, cloud: 10});
    expect(w.dayWeather(forecast(), DAY)).toBeNull();
    expect(w.dayWeather({}, DAY)).toBeNull();
  });

  test("sun, rain, thunder and wind each say what to do", () => {
    const calm = {maxTemperature: 30, rainMm: 0, thunder: false, maxWind: 10,
      maxUv: 11, cloud: 10};
    const sunny = w.weatherLines(calm, "nairobi").join("\n");
    expect(sunny).toContain("Today in Nairobi: sunny (weather: Google Maps)");
    expect(sunny).toContain("hat and sunscreen");
    expect(sunny).not.toContain("30"); // no stored forecast figures
    expect(sunny).not.toMatch(/Rain|Thunder|wind/);
    const storm = w.weatherLines({...calm, cloud: 95, rainMm: 6,
      thunder: true, maxWind: 40}, "kisumu").join("\n");
    expect(storm).toContain("cloudy, with rain");
    expect(storm).toContain("slippery");
    expect(storm).toContain("stop work at height");
    expect(storm).toContain("Strong wind");
    expect(storm).not.toContain("sunscreen");
  });
});

describe("asking the weather service", () => {
  const ask = (location, cache = new Map()) =>
    w.siteWeatherLines(location, DAY, cache);

  test("only a town's coordinates are sent, once per town", async () => {
    const asked = [];
    w.setWeatherFetchForTesting(async (url) => {
      asked.push(url);
      return forecast(hour("2026-12-16T09:00:00Z"));
    });
    const cache = new Map();
    const lines = await ask("SYNTHETIC Towers, Secret Lane, Nakuru", cache);
    await ask("Nakuru", cache);
    expect(lines[0]).toContain("in Nakuru");
    expect(asked).toEqual(["https://weather.googleapis.com/v1/forecast/" +
      "hours:lookup?location.latitude=-0.3&location.longitude=36.1&hours=24"]);
  });

  test("no town or no answer: the general advice", async () => {
    let asked = 0;
    w.setWeatherFetchForTesting(async () => {
      asked++;
      throw new Error("SYNTHETIC offline");
    });
    expect(await ask("SYNTHETIC place")).toEqual(w.UNKNOWN_WEATHER_LINES);
    expect(asked).toBe(0);
    expect(await ask("Nairobi")).toEqual(w.UNKNOWN_WEATHER_LINES);
    expect(asked).toBe(1);
  });
});
