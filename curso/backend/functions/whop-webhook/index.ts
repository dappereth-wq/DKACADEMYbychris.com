// Supabase Edge Function: recibe los webhooks de Whop y activa o desactiva el acceso al curso.
// Despliegue: supabase functions deploy whop-webhook --no-verify-jwt
// Secretos:   supabase secrets set WHOP_WEBHOOK_SECRET=ws_xxx
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const SECRET = Deno.env.get("WHOP_WEBHOOK_SECRET") ?? "";
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

async function hmacB64(key: string, msg: string) {
  const k = await crypto.subtle.importKey("raw", new TextEncoder().encode(key), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", k, new TextEncoder().encode(msg));
  return btoa(String.fromCharCode(...new Uint8Array(sig)));
}
function safeEq(a: string, b: string) {
  if (a.length !== b.length) return false;
  let r = 0; for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}
// Standard Webhooks: HMAC-SHA256 de "{id}.{timestamp}.{body}", cabecera "v1,<base64>"
async function verify(req: Request, body: string) {
  const id = req.headers.get("webhook-id"), ts = req.headers.get("webhook-timestamp"), sh = req.headers.get("webhook-signature");
  if (!SECRET || !id || !ts || !/^\d+$/.test(ts) || !sh) return false;
  if (Math.abs(Date.now() / 1000 - Number(ts)) > 60 * 60) return false; // 1 h de margen para reintentos
  const expected = await hmacB64(SECRET, `${id}.${ts}.${body}`);
  return sh.split(" ").some((p) => { const [v, s] = p.split(","); return v === "v1" && !!s && safeEq(s, expected); });
}
const toDate = (v: unknown) => v == null ? null : new Date(typeof v === "number" ? (v < 1e12 ? v * 1000 : v) : String(v)).toISOString();

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("ok");
  const body = await req.text();
  if (!(await verify(req, body))) return new Response("firma inválida", { status: 401 });

  const evt = JSON.parse(body);
  const type: string = evt.type ?? evt.action ?? "";
  const d = evt.data ?? {};
  const email: string | undefined = d.user?.email ?? d.email ?? d.member?.email ?? d.customer?.email;
  const membershipId: string | undefined = d.id ?? d.membership_id ?? d.membership?.id;

  let status: string | null = null;
  if (/membership\.(activated|went_valid)/.test(type)) status = "active";
  else if (/membership\.(deactivated|went_invalid)/.test(type)) status = "expired";
  else if (/membership\.updated/.test(type)) status = ["active", "trialing", "completed"].includes(d.status) ? "active" : (d.status === "past_due" ? "past_due" : "canceled");

  if (!status || !email || !membershipId) {
    console.log("evento ignorado", type, JSON.stringify(d).slice(0, 500));
    return new Response("ignorado");
  }
  const { error } = await db.from("memberships").upsert({
    email: email.toLowerCase(),
    status,
    provider: "whop",
    provider_membership_id: membershipId,
    current_period_end: toDate(d.renewal_period_end ?? d.expires_at ?? null),
    actualizado: new Date().toISOString(),
  }, { onConflict: "provider_membership_id" });
  if (error) { console.error(error); return new Response("error", { status: 500 }); }
  return new Response("ok");
});
