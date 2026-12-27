// Daglig påminnelse kl. 20 til den som ikke har logget. Legges ut med verify_jwt = false: funksjonen sjekker selv.
import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const cors = { "access-control-allow-origin": "*", "access-control-allow-headers": "authorization, apikey, content-type, x-client-info" };
const out = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status, headers: { ...cors, "content-type": "application/json" } });
async function settings() {
  let { data, error } = await db.rpc("remind_settings");
  if (error) throw error;
  if (!data.vapid_public) {
    const k = webpush.generateVAPIDKeys();
    ({ data, error } = await db.rpc("remind_settings", { pub: k.publicKey, priv: k.privateKey }));
    if (error) throw error;
  }
  return data;
}
async function send(user: string, body: string) {
  const { data } = await db.from("push_subs").select("endpoint, sub").eq("user_id", user);
  let n = 0;
  for (const s of data ?? []) {
    try { await webpush.sendNotification(s.sub, JSON.stringify({ title: "GymPack", body })); n++; }
    catch (e) { if ([404, 410].includes((e as { statusCode?: number }).statusCode ?? 0)) await db.from("push_subs").delete().eq("endpoint", s.endpoint); else console.error(e); }
  }
  return n;
}
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const s = await settings();
  if (req.method === "GET") return out({ key: s.vapid_public });
  webpush.setVapidDetails("https://github.com", s.vapid_public, s.vapid_private);
  if (req.headers.get("x-cron-secret") !== s.cron_secret) {
    // Innlogget bruker: testvarsel til seg selv
    const { data } = await db.auth.getUser((req.headers.get("authorization") ?? "").replace(/^Bearer /i, ""));
    if (!data?.user) return out({ error: "ingen tilgang" }, 401);
    return out({ sent: await send(data.user.id, "Varsler er på. Du får beskjed kl. 20 hvis noe mangler.") });
  }
  const now = new Date(), tz = "Europe/Oslo";
  const hour = +new Intl.DateTimeFormat("en-GB", { timeZone: tz, hour: "2-digit", hourCycle: "h23" }).format(now);
  if (hour !== 20) return out({ skipped: hour });
  const day = new Intl.DateTimeFormat("en-CA", { timeZone: tz }).format(now);
  const { data: season } = await db.from("docs").select("data").eq("path", "config/season").maybeSingle();
  if (day > (season?.data?.end ?? "2027-06-20") || day < (season?.data?.start ?? "2026-12-28")) return out({ skipped: "utenfor sesongen" });
  const { data: members } = await db.from("members").select("user_id");
  let sent = 0;
  for (const { user_id: u } of members ?? []) {
    const has = async (c: string) => ((await db.from("docs").select("path").like("path", `${c}/${u}/items/%`).eq("data->>day", day).limit(1)).data ?? []).length > 0;
    const [w, m] = [await has("workouts"), await has("meals")];
    if (w && m) continue;
    sent += await send(u, !w && !m ? "Middag og trening er ikke logget i dag." : !m ? "Husk å dele et bilde av middagen." : "Har du trent i dag? Logg økta med ett trykk.");
  }
  return out({ sent });
});
