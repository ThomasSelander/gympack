import { dailyMetrics, okt, workoutMetrics } from "./garmin.ts";

function equal(actual: unknown, expected: unknown) {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) throw new Error("Feil Garmin-felt");
}

Deno.test("Private dagstall følger feltene i Garmin Personal API og beholder gyldige nullverdier", async () => {
  const day = "2027-01-03";
  const responses: Record<string, unknown> = {
    [`/usersummary-service/v2/dailysummaries?startDate=${day}&endDate=${day}`]: {
      data: [
        { calendarDate: day, heartRate: { restingValue: 51 }, stress: { avgLevel: 0 }, bodyBattery: { latestValue: 77 }, uuid: "privat" },
        { calendarDate: "2027-01-01", stress: { avgLevel: 10 } },
      ],
    },
    [`/hrv-service/hrv/daily/${day}/${day}`]: { hrvSummaries: [{ calendarDate: day, lastNightAvg: 63 }] },
    [`/metrics-service/metrics/maxmet/daily/${day}/${day}`]: [
      { generic: { calendarDate: day, vo2MaxValue: 44 }, cycling: { calendarDate: day, vo2MaxPreciseValue: 49.7 } },
    ],
  };
  const data = await dailyMetrics((path) => Promise.resolve(responses[path]), day, day);
  equal(data, { [day]: { restHR: 51, stress: 0, battery: 77, hrv: 63, vo2_generic: 44, vo2_cycling: 50 } });
});

Deno.test("Manglende tilgang, avvikende data og manglende målinger blir ikke til null", async () => {
  const day = "2027-01-04";
  const data = await dailyMetrics((path) => {
    if (path.startsWith("/metrics")) return Promise.reject(new Error("Ingen tilgang"));
    if (path.startsWith("/hrv")) return Promise.resolve({ hrvSummaries: [null, { calendarDate: day, lastNightAvg: 59 }] });
    return Promise.resolve({ data: [{ calendarDate: day, stress: { avgLevel: -1 }, bodyBattery: { latestValue: 109 } }] });
  }, day, day);
  equal(data, { [day]: { hrv: 59 } });
});

Deno.test("Private økttall inkluderer bare puls, kalorier og sonetid i sekunder", () => {
  equal(workoutMetrics({ averageHR: 157.7, maxHR: 170, calories: 543, hrTimeInZone_1: 0, hrTimeInZone_2: 301.1, startLatitude: 60 }),
    { avgHR: 158, maxHR: 170, kcal: 543, zone1: 0, zone2: 301 });
  equal(workoutMetrics({ calories: null, maxHR: -1, hrTimeInZone_1: "10" }), {});
});

Deno.test("Delt Garmin-økt har distanse og stigning uten private felt eller identifikatorer fra klokka", () => {
  const raw = {
    activityId: 42, startTimeLocal: "2027-01-03 09:15:23", activityType: { typeKey: "running" },
    duration: 1876, averageHR: 156, maxHR: 186, calories: 410, hrTimeInZone_1: 10, elevationGain: 81,
    distance: 5000, uuid: "privat", startLatitude: 63,
  };
  const shared = okt(raw);
  if (!shared) throw new Error("Manglende økt");
  equal(Object.keys(shared).sort(), ["created", "day", "elev", "gid", "km", "sec", "sport", "src", "time", "title"]);
  equal([shared.km, shared.elev], [5, 81]);
});
