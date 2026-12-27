// Ny bruker med gruppekode. Legges ut med verify_jwt = false: gruppekoden er sjekken, og bare tre slipper inn.
import { createClient } from "npm:@supabase/supabase-js@2";
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const cors = { "access-control-allow-origin": "*", "access-control-allow-headers": "authorization, apikey, content-type, x-client-info" };
const out = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status, headers: { ...cors, "content-type": "application/json" } });
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return out({ error: "metode" }, 405);
  const b = await req.json().catch(() => ({}));
  const email = String(b.email ?? "").trim(), password = String(b.password ?? ""), code = String(b.code ?? "");
  if (!/^\S+@\S+\.\S+$/.test(email)) return out({ error: "Skriv en gyldig e-post." }, 400);
  if (password.length < 8) return out({ error: "Passordet må ha minst 8 tegn." }, 400);
  const { data: ok } = await db.rpc("code_ok", { code });
  if (!ok) return out({ error: "Feil gruppekode, eller gruppa er full." }, 403);
  const { data, error } = await db.auth.admin.createUser({ email, password, email_confirm: true });
  if (error) return out({ error: /registered|exists/i.test(error.message) ? "E-posten er i bruk. Trykk «Logg inn» i stedet." : "Brukeren kunne ikke lages. Prøv et annet passord." }, 400);
  const { data: added } = await db.rpc("add_member", { uid: data.user.id, code });
  if (!added) { await db.auth.admin.deleteUser(data.user.id); return out({ error: "Gruppa er full." }, 403); }
  return out({ ok: true });
});
