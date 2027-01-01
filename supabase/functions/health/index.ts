// Søvn, skritt og økter fra Garmin (personlig API-nøkkel) og Apple Helse (snarvei på iPhone). Legges ut med verify_jwt = false: funksjonen sjekker selv.
import { createClient } from "npm:@supabase/supabase-js@2";
import { dailyMetrics, okt, workoutMetrics } from "./garmin.ts";
import { fillScores } from "./score.js";
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const cors = { "access-control-allow-origin": "*", "access-control-allow-headers": "authorization, apikey, content-type, x-client-info" };
const out = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status, headers: { ...cors, "content-type": "application/json" } });
const srv = async (op: string, a: Record<string, unknown> = {}) => { const { data, error } = await db.rpc("health_srv", { op, ...a }); if (error) throw error; return data; };
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));
const today = () => new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Oslo" }).format(new Date());
const back = (d: string, n: number) => new Date(Date.parse(d + "T12:00:00Z") - n * 864e5).toISOString().slice(0, 10);

const G = "https://personal.connectapi.garmin.com";
class Msg extends Error {}
// Lokal tid fra Garmin, som millisekunder eller ISO-tekst
const klokke = (v: unknown) => /^\d+$/.test(String(v)) ? new Date(Number(v)).toISOString().slice(11, 16) : String(v ?? "").match(/[T ](\d\d:\d\d)/)?.[1] ?? null;
async function garmin(key: string, days: number, fra?: string | null, insights = false) {
  const t = await fetch(G + "/personalapitoken-service/personal-api/personal-api-key/token", { method: "POST", headers: { accept: "*/*", authorization: "ApiKey " + key }, signal: AbortSignal.timeout(20000) });
  if (t.status === 429) throw new Msg("Garmin har mange forespørsler nå. Vi prøver igjen senere.");
  if ([400, 401, 403, 404].includes(t.status)) throw new Msg("Garmin godtok ikke nøkkelen. Den kan være utløpt eller slettet. Lag en ny på Garmin Connect.");
  if (!t.ok) throw new Msg("Garmin svarer ikke akkurat nå. Vi prøver igjen senere.");
  const token = (await t.text()).trim(), end = today(), start = back(end, days - 1);
  let limited = false;
  const request = async (path: string, timeout = 20000) => {
    const r = await fetch(G + path, { headers: { accept: "*/*", authorization: "Bearer " + token }, signal: AbortSignal.timeout(timeout) });
    limited = r.status === 429;
    if (!r.ok) { console.error("garmin", path.split("?")[0], r.status); if (r.status === 404) return []; throw new Msg("Garmin svarer ikke akkurat nå. Vi prøver igjen senere."); }
    const s = await r.text(); if (!s) return [];
    return JSON.parse(s);
  };
  const get = async (path: string) => {
    const j = await request(path); return Array.isArray(j) ? j : Object.values(j ?? {}).find(Array.isArray) ?? [];
  };
  const by: Record<string, Record<string, unknown>> = {}, row = (d: unknown) => /^\d{4}-\d\d-\d\d$/.test(String(d)) ? by[String(d)] ??= { day: d, src: "garmin" } : null;
  for (const x of await get(`/usersummary-service/stats/steps/daily/${start}/${end}`)) { const r = row(x?.calendarDate); if (r && x.totalSteps != null) { r.steps = x.totalSteps; if (x.stepGoal) r.goal = x.stepGoal; if (x.totalDistance) r.dist = x.totalDistance; } }
  await wait(600);
  for (const x of await get(`/sleep-service/sleep/dailySleepSummariesByDate?startDate=${start}&endDate=${end}`)) { const r = row(x?.calendarDate); if (r && x.sleepTimeSeconds > 0) { r.sleep = x.sleepTimeSeconds; const s = x.sleepScores?.overall?.value; if (s) r.score = s; r.deep = x.deepSleepSeconds; r.light = x.lightSleepSeconds; r.rem = x.remSleepSeconds; r.awake = x.awakeSleepSeconds; r.bed = klokke(x.sleepStartTimestampLocal); r.up = klokke(x.sleepEndTimestampLocal); } }
  const rows: Record<string, unknown>[] = fillScores(Object.values(by).filter((r) => "steps" in r || "sleep" in r));
  const acts: Record<string, unknown>[] = [];
  const entries: Record<string, Record<string, number>> = {};
  if (fra) {
    await wait(600);
    for (const activity of await get(`/activitylist-service/activities/search/activities?start=0&limit=60&startDate=${fra}&endDate=${end}`)) {
      const shared = okt(activity);
      if (!shared || String(shared.day) < fra) continue;
      acts.push(shared);
      if (insights) {
        const metrics = workoutMetrics(activity);
        if (Object.keys(metrics).length) entries["g" + shared.gid] = metrics;
      }
    }
  }
  if (insights) {
    Object.assign(entries, await dailyMetrics(async (path) => {
      if (limited) return [];
      await wait(600);
      return request(path, 5000);
    }, start, end));
  }
  return { rows, acts, entries };
}
async function sync(uid: string, key: string, fra?: string | null) {
  await srv("try", { uid });
  try {
    const { data } = await db.rpc("garmin_private", { uid });
    const { rows, acts, entries } = await garmin(key, 14, fra, data === true);
    await srv("put", { uid, rows });
    const n = acts.length ? await srv("acts", { uid, rows: acts }) : 0;
    if (Object.keys(entries).length) {
      const { error } = await db.rpc("garmin_private", { uid, entries });
      if (error) console.error("garmin_private", error.code);
    }
    await srv("done", { uid });
    return n as number;
  }
  catch (e) { const m = e instanceof Msg ? e.message : "Garmin svarer ikke akkurat nå. Vi prøver igjen senere."; if (!(e instanceof Msg)) console.error("Garmin-synkronisering feilet"); await srv("done", { uid, val: m }); throw new Msg(m); }
}

// Tall fra Snarveier kommer som tekst, med norsk eller engelsk skrivemåte
const one = (s: string) => { s = s.replace(/[\s\u00a0\u202f]/g, ""); if (/^\d{1,3}([.,]\d{3})+$/.test(s)) s = s.replace(/[.,]/g, ""); const n = parseFloat(s.replace(",", ".")); return isFinite(n) && n >= 0 ? n : 0; };
const lines = (v: unknown) => (Array.isArray(v) ? v : String(v ?? "").split("\n")).map((x) => String(x).trim()).filter(Boolean);
export const steps = (v: unknown) => { const n = Math.round(lines(v).reduce((a, x) => a + one(x), 0)); return n > 0 && n <= 150000 ? n : null; };
export const sleep = (v: unknown) => {
  const n = Math.round(lines(v).reduce((a, x) => {
    const c = x.match(/^(\d+):(\d\d)(?::(\d\d))?$/), t = x.match(/(\d+)\s*(?:t|h)/i), m = x.match(/(\d+)\s*m/i);
    return a + (c ? +c[1] * 3600 + +c[2] * 60 + +(c[3] ?? 0) : t || m ? +(t?.[1] ?? 0) * 3600 + +(m?.[1] ?? 0) * 60 : one(x));
  }, 0) * 1000) / 1000;
  const s = /[:a-zæøå]/i.test(String(v ?? "")) ? n : n <= 24 ? n * 3600 : n <= 1440 ? n * 60 : n; // timer, minutter eller sekunder
  return s >= 600 && s <= 86400 ? Math.round(s) : null;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return out({ error: "metode" }, 405);
  try {
    const cron = req.headers.get("x-cron-secret");
    if (cron) {
      if (!await srv("cron", { val: cron })) return out({ error: "ingen tilgang" }, 401);
      let ok = 0, bad = 0;
      const b = await req.json().catch(() => ({}));
      if (b.proev) { const [d] = await srv("due", { uid: b.proev }); return out(d ? (await garmin(d.key, 2, back(today(), 30))).acts.map((a) => ({ sport: a!.sport, own: a!.own, min: Math.round(+a!.sec! / 60), km: a!.km, day: a!.day })) : []); }
      for (const { uid, key, fra } of await srv("due")) { try { await sync(uid, key, fra); ok++; } catch { bad++; } await wait(1000); }
      return out({ ok, bad });
    }
    const b = await req.json().catch(() => ({}));
    if (b.nokkel) {
      const row: Record<string, unknown> = { day: today(), src: "apple", steps: steps(b.skritt), sleep: sleep(b.sovn) };
      if (!await srv("apple", { val: String(b.nokkel).trim().slice(0, 80), rows: [row] })) { await wait(1000); return out({ melding: "Feil nøkkel. Lag en ny i GymPack." }, 401); }
      return out({ melding: row.steps || row.sleep ? `Sendt til GymPack: ${row.steps ?? "ingen"} skritt, ${row.sleep ? Math.floor(+row.sleep / 3600) + " t " + Math.round(+row.sleep % 3600 / 60) + " min" : "ingen"} søvn.` : "GymPack fikk ingen tall. Sjekk at Snarveier har tilgang til Helse." });
    }
    const { data } = await db.auth.getUser((req.headers.get("authorization") ?? "").replace(/^Bearer /i, "")), uid = data?.user?.id;
    if (!uid || !await srv("member", { uid })) return out({ error: "Logg inn på nytt." }, 401);
    if (b.op === "connect") {
      const key = String(b.key ?? "").trim(); if (!/^\S{16,4000}$/.test(key)) return out({ error: "Lim inn hele nøkkelen fra Garmin Connect." }, 400);
      const { rows } = await garmin(key, 14); await srv("connect", { uid, val: key }); await srv("put", { uid, rows }); await srv("done", { uid });
      return out({ ok: true, days: rows.length, sleep: rows.filter((r) => r.sleep).length });
    }
    if (b.op === "sync") { const [d] = await srv("due", { uid }); const n = d ? await sync(uid, d.key, d.fra) : 0; return out({ ok: true, ran: !!d, okter: n }); }
    return out({ error: "ukjent" }, 400);
  } catch (e) {
    if (e instanceof Msg) return out({ error: e.message }, 400);
    console.error("Helseforespørsel feilet"); return out({ error: "Noe gikk galt. Prøv igjen." }, 500);
  }
});
