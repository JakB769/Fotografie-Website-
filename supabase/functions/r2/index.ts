// Signiert Uploads nach Cloudflare R2 und löscht Dateien dort.
// Nur der Fotograf (Eintrag in public.admins) darf das. Die R2-Schlüssel liegen nur hier als Secrets.
import { createClient } from "npm:@supabase/supabase-js@2";
import { AwsClient } from "npm:aws4fetch@1.0.20";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { ...cors, "Content-Type": "application/json" } });

// Erlaubte Pfade: <galerie-uuid>/<foto-uuid>[_t|_o|_f].<endung>
const KEY = /^[0-9a-f-]{36}\/[0-9a-f-]{36}(_t|_o|_f)?\.[a-z0-9]{1,5}$/;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const token = (req.headers.get("Authorization") || "").replace(/^Bearer /, "");
    const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: `Bearer ${token}` } },
    });
    const { data: { user } } = await sb.auth.getUser(token);
    if (!user) return json({ error: "nicht angemeldet" }, 401);
    const { data: adm } = await sb.from("admins").select("user_id").eq("user_id", user.id).maybeSingle();
    if (!adm) return json({ error: "kein Fotografen-Konto" }, 403);

    const endpoint = Deno.env.get("R2_ENDPOINT"), id = Deno.env.get("R2_ACCESS_KEY_ID"), secret = Deno.env.get("R2_SECRET_ACCESS_KEY");
    const bucket = Deno.env.get("R2_BUCKET") || "fotogalerie";
    if (!endpoint || !id || !secret) return json({ error: "R2 ist noch nicht eingerichtet (Secrets fehlen)" }, 500);
    const r2 = new AwsClient({ accessKeyId: id, secretAccessKey: secret, service: "s3", region: "auto" });
    const base = `${endpoint.replace(/\/+$/, "")}/${bucket}/`;

    const body = await req.json();
    const keys: string[] = (body.keys || []).map((k: { key?: string } | string) => typeof k === "string" ? k : k.key);
    if (!keys.length || keys.length > 1000 || !keys.every((k) => KEY.test(k))) return json({ error: "ungültige Pfade" }, 400);

    if (body.action === "sign") {
      const urls = await Promise.all(keys.map(async (k) => {
        const u = new URL(base + k);
        u.searchParams.set("X-Amz-Expires", "3600");
        const signed = await r2.sign(u.toString(), { method: "PUT", aws: { signQuery: true } });
        return signed.url;
      }));
      return json({ urls });
    }
    if (body.action === "delete") {
      const res = await Promise.all(keys.map((k) => r2.fetch(base + k, { method: "DELETE" }).then((r) => r.status)));
      const failed = keys.filter((_, i) => res[i] >= 300 && res[i] !== 404);
      return json({ deleted: keys.length - failed.length, failed });
    }
    if (body.action === "check") {
      // Für die Einrichtung: liefert, ob ein Objekt existiert (HEAD)
      const r = await r2.fetch(base + keys[0], { method: "HEAD" });
      return json({ status: r.status });
    }
    return json({ error: "unbekannte Aktion" }, 400);
  } catch (e) {
    return json({ error: String(e?.message || e) }, 500);
  }
});
