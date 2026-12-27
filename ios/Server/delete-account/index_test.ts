import { accountHandler } from "./handler.ts";

function expect(check: boolean) {
  if (!check) throw new Error("Uventet kall ved kontosletting");
}

Deno.test("Sletting krever gyldig økt og passord. Bruker-ID kommer alltid fra Auth.", async () => {
  const origin = "https://test.invalid";
  const user = { id: "11111111-1111-4111-8111-111111111111", email: "ada@example.test" };
  let removed = false, deleted = false, denyStorage = true;
  const handler = accountHandler(origin, "fixture", "server", async (input, options) => {
    const url = new URL(String(input));
    const body = await new Response(options?.body ?? "{}").json();
    const authorization = new Headers(options?.headers).get("authorization");
    expect(url.origin === origin);
    switch (url.pathname) {
      case "/auth/v1/user":
        expect(authorization === "Bearer verified");
        return Response.json(user);
      case "/auth/v1/token":
        expect(body.email === user.email);
        if (body.password !== "valid") return Response.json({ message: "Rejected" }, { status: 400 });
        return Response.json({ user, access_token: "access", refresh_token: "refresh", expires_in: 3600 });
      case "/auth/v1/logout":
        return new Response(null, { status: 204 });
      case "/rest/v1/rpc/account_photos":
        expect(authorization === "Bearer server" && body.uid === user.id);
        return Response.json(removed ? [] : [{ name: user.id + "_sample.jpg" }]);
      case "/storage/v1/object/photos":
        expect(options?.method === "DELETE" && body.prefixes[0] === user.id + "_sample.jpg");
        if (denyStorage) return Response.json({ error: "Rejected" }, { status: 403 });
        removed = true;
        return Response.json([]);
      case "/auth/v1/admin/users/" + user.id:
        if (options?.method === "GET") return Response.json(user);
        expect(authorization === "Bearer server" && options?.method === "DELETE" && removed);
        deleted = true;
        return Response.json(user);
      default:
        throw new Error("Ukjent adresse");
    }
  });
  const call = (password: string, session = true) =>
    handler(new Request(origin, {
      method: "POST",
      headers: session ? { Authorization: "Bearer verified" } : {},
      body: JSON.stringify({ password, uid: "untrusted", email: "other@example.test" }),
    }));
  const preflight = await handler(new Request(origin, { method: "OPTIONS" }));
  expect(preflight.status === 204 && preflight.headers.get("access-control-allow-headers")?.includes("authorization") === true);
  const denied = await call("valid", false);
  expect(denied.status === 401 && denied.headers.get("access-control-allow-origin") === "*");
  expect((await call("invalid")).status === 400 && !removed && !deleted);
  expect((await call("valid")).status === 503 && !deleted);
  denyStorage = false;
  expect((await call("valid")).status === 200 && deleted && removed);
});
