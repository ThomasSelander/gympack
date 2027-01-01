// Garmins navn på aktiviteter til typene i appen. Resten blir «Annet» med eget navn, og motorkjøring og pust hoppes over.
const NAVN: Record<string, string> = { indoor_cardio: "Kondisjonstrening", hiit: "Intervalltrening", elliptical: "Ellipsemaskin", stair_climbing: "Trappemaskin", floor_climbing: "Trapper", indoor_rowing: "Roing", rowing: "Roing", bouldering: "Buldring", indoor_climbing: "Klatring", rock_climbing: "Klatring", tennis: "Tennis", padel: "Padel", paddelball: "Padel", badminton: "Badminton", squash: "Squash", basketball: "Basketball", volleyball: "Volleyball", handball: "Håndball", golf: "Golf", boxing: "Boksing", mixed_martial_arts: "Kampsport", pilates: "Pilates", multi_sport: "Multisport", snowboarding: "Snøbrett", resort_snowboarding: "Snøbrett", skating: "Skøyter", ice_hockey: "Ishockey", fitness_equipment: "Treningsapparat", other: "Økt" };
type Activity = {
  activityId: number;
  parentId?: number;
  activityType?: { typeKey?: string };
  startTimeLocal: string;
  duration: number;
  distance?: number;
  elevationGain?: number;
};
export function okt(a: Activity) {
  const k = String(a?.activityType?.typeKey ?? "other"), m = String(a?.startTimeLocal ?? "").match(/^(\d{4}-\d\d-\d\d)[ T](\d\d:\d\d)/), sec = Math.round(+a?.duration || 0);
  if (!m || !a.activityId || a.parentId || sec < 300 || /motor|driving|racing|atv|fly|snowmobil|breath|meditat|gaming|e_sport|hunting|fishing|sleep/.test(k)) return null;
  const sport = /american_football/.test(k) ? "annet" : /soccer|football/.test(k) ? "fotball" : /strength/.test(k) ? "styrke" : /run|treadmill/.test(k) ? "lop" : /cycl|bik|ride|bmx/.test(k) ? "sykkel" : /skiing/.test(k) ? "ski" : /walk|hik|mountaineering/.test(k) ? "tur" : /swim/.test(k) ? "svom" : /yoga/.test(k) ? "yoga" : "annet";
  const b = k.replace(/_(v\d|ws)$/, ""), own = sport === "annet" ? NAVN[b] ?? (b[0].toUpperCase() + b.slice(1).replaceAll("_", " ")).slice(0, 30) : null;
  const h = +m[2].slice(0, 2), T: Record<string, string> = { lop: "Løpetur", styrke: "Styrke", sykkel: "Sykkeltur", ski: "Skitur", tur: "Gåtur", svom: "Svømming", fotball: "Fotball", yoga: "Yoga" };
  const r: Record<string, unknown> = { gid: a.activityId, src: "garmin", sport, day: m[1], time: m[2], sec, created: Date.now(), title: `${own ?? T[sport]} ${h < 5 ? "om natta" : h < 10 ? "om morgenen" : h < 12 ? "på formiddagen" : h < 17 ? "på ettermiddagen" : "på kvelden"}` };
  if (own) r.own = own;
  if (["lop", "sykkel", "ski", "tur", "svom"].includes(sport)) { if (a.distance != null && a.distance > 0) r.km = Math.round(a.distance) / 1000; if (a.elevationGain != null && a.elevationGain >= 1) r.elev = Math.round(a.elevationGain); }
  return r;
}

// Garmin Connect Personal API (Swagger). Les bare feltene som vises i appen.
type Metrics = Record<string, number>;
type Entries = Record<string, Metrics>;
type Item = Record<string, unknown>;

function object(input: unknown): Item {
  return input && typeof input === "object" ? input as Item : {};
}

function metric(row: Metrics, key: string, value: unknown, min: number, max: number) {
  if (typeof value === "number" && value >= min && value <= max) row[key] = Math.round(value);
}

export function workoutMetrics(activity: unknown): Metrics {
  const a = object(activity), row: Metrics = {};
  metric(row, "avgHR", a.averageHR, 1, 300);
  metric(row, "maxHR", a.maxHR, 1, 300);
  metric(row, "kcal", a.calories, 1, 100000);
  for (let i = 1; i <= 5; i++) {
    metric(row, "zone" + i, a["hrTimeInZone_" + i], 0, 604800);
  }
  return row;
}

export async function dailyMetrics(get: (path: string) => Promise<unknown>, start: string, end: string) {
  const entries: Entries = {};
  const add = (day: unknown, values: Metrics) => {
    if (typeof day === "string" && /^\d{4}-\d\d-\d\d$/.test(day) && day >= start && day <= end && Object.keys(values).length) {
      Object.assign(entries[day] ??= {}, values);
    }
  };
  // Ulike enheter gir ulike datasett. Et manglende datasett skal ikke stoppe resten.
  const read = async (path: string, key?: string): Promise<Item[]> => {
    try {
      const response = await get(path);
      const rows = key ? object(response)[key] : response;
      return Array.isArray(rows) ? rows.map(object) : [];
    } catch {
      return [];
    }
  };
  for (const daily of await read(`/usersummary-service/v2/dailysummaries?startDate=${start}&endDate=${end}`, "data")) {
    const row: Metrics = {};
    metric(row, "restHR", object(daily.heartRate).restingValue, 1, 300);
    metric(row, "stress", object(daily.stress).avgLevel, 0, 100);
    metric(row, "battery", object(daily.bodyBattery).latestValue, 5, 100);
    add(daily.calendarDate, row);
  }
  for (const hrv of await read(`/hrv-service/hrv/daily/${start}/${end}`, "hrvSummaries")) {
    const row: Metrics = {};
    metric(row, "hrv", hrv.lastNightAvg, 1, 1000);
    add(hrv.calendarDate, row);
  }
  for (const daily of await read(`/metrics-service/metrics/maxmet/daily/${start}/${end}`)) {
    // Behold separate serier for vanlig VO₂-maks, sykling og roing.
    for (const sport of ["generic", "cycling", "rowing"]) {
      const data = object(daily[sport]), row: Metrics = {};
      metric(row, "vo2_" + sport, data.vo2MaxValue ?? data.vo2MaxPreciseValue, 1, 150);
      add(data.calendarDate, row);
    }
  }
  return entries;
}
