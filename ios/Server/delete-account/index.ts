// Legges ut med verify_jwt=false. getUser sjekker JWT før ny innlogging med passord.
import { accountHandler } from "./handler.ts";

Deno.serve(accountHandler(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_ANON_KEY")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
));
