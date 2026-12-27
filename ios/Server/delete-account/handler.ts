import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "access-control-allow-origin": "*",
  "access-control-allow-methods": "POST, OPTIONS",
  "access-control-allow-headers": "authorization, apikey, content-type",
};

function error(status: number, message: string) {
  return Response.json({ error: message }, { status, headers: cors });
}

export function accountHandler(url: string, publicKey: string, serviceKey: string, transport: typeof fetch = fetch) {
  const options = {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    global: { fetch: transport },
  };
  const admin = createClient(url, serviceKey, options);
  return async (request: Request) => {
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
    if (request.method !== "POST") return error(405, "Ugyldig metode.");
    const bearer = request.headers.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1];
    if (!bearer) return error(401, "Logg inn på nytt.");
    try {
      const { data: { user }, error: authError } = await admin.auth.getUser(bearer);
      if (authError || !user?.email) return error(401, "Logg inn på nytt.");
      const body = await request.json().catch(() => null);
      if (typeof body?.password !== "string" || !body.password) return error(400, "Skriv passordet ditt.");

      // Bruk alltid ID og e-post fra Auth. Hold den korte passordøkten adskilt fra admin.
      const verifier = createClient(url, publicKey, options);
      const { data, error: loginError } = await verifier.auth.signInWithPassword({
        email: user.email,
        password: body.password,
      });
      if (loginError?.status === 429) return error(429, "Vent litt og prøv igjen.");
      if (loginError || data.user?.id !== user.id) return error(400, "Passordet stemmer ikke.");
      await verifier.auth.signOut({ scope: "local" });

      // Storage må rydde selve filene før Auth kan slette en bruker som eier bilder.
      // Les alltid første parti på nytt. Ved delvis feil kan samme bruker prøve igjen.
      let previous: string | undefined;
      for (;;) {
        const { data: photos, error: listError } = await admin.rpc("account_photos", { uid: user.id });
        if (listError || !Array.isArray(photos)) throw new Error();
        if (photos.length === 0) break;
        const names = photos.map((row) => row.name as string);
        if (names[0] === previous || names.some((name) => !name.startsWith(user.id + "_"))) throw new Error();
        previous = names[0];
        const { error: storageError } = await admin.storage.from("photos").remove(names);
        if (storageError) throw storageError;
      }
      const { error: deleteError } = await admin.auth.admin.deleteUser(user.id);
      if (deleteError) throw deleteError;
      return Response.json({ ok: true }, { headers: cors });
    } catch {
      return error(503, "Slettingen kunne ikke fullføres. Prøv igjen.");
    }
  };
}
