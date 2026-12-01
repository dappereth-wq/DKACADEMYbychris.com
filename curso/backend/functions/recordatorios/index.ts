// Supabase Edge Function: envía un recordatorio por correo a los alumnos que llevan 4+ días sin estudiar.
// Programar a diario con pg_cron (ver README). Usa Resend para enviar correos.
// Secretos: supabase secrets set RESEND_API_KEY=re_xxx REMITENTE="DK Academy <curso@dkacademy.online>"
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const KEY = Deno.env.get("RESEND_API_KEY")!;
const FROM = Deno.env.get("REMITENTE") ?? "DK Academy <curso@dkacademy.online>";
const URL_CURSO = "https://dkacademy.online/curso/";

Deno.serve(async () => {
  const limite = new Date(Date.now() - 4 * 864e5).toISOString();
  const tope = new Date(Date.now() - 5 * 864e5).toISOString(); // solo el día 4, para no repetir cada día
  const { data: alumnos, error } = await db.from("profiles")
    .select("id,email,nombre").eq("recordatorios", true).lt("ultima_actividad", limite).gt("ultima_actividad", tope);
  if (error) return new Response(error.message, { status: 500 });
  let enviados = 0;
  for (const a of alumnos ?? []) {
    const { data: activo } = await db.rpc("has_active_membership", { uid: a.id });
    if (!activo) continue;
    const nombre = a.nombre ? ` ${a.nombre}` : "";
    const r = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${KEY}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        from: FROM, to: a.email, subject: "Tu siguiente lección te está esperando",
        html: `<p>Hola${nombre},</p><p>Llevas unos días sin pasar por el curso. Diez minutos hoy valen más que dos horas el domingo.</p><p><a href="${URL_CURSO}">Continuar donde lo dejé →</a></p><p>— Chris · DK Academy</p><p style="font-size:12px;color:#888">Puedes desactivar estos recordatorios desde tu perfil en el curso.</p>`,
      }),
    });
    if (r.ok) enviados++;
  }
  return new Response(JSON.stringify({ enviados }), { headers: { "Content-Type": "application/json" } });
});
