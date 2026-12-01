# Curso Básico DK · plataforma

Área de alumnos en `dkacademy.online/curso/`. Suscripción de $70/mes cobrada con Whop; cuentas, progreso y quizzes en Supabase.

## Cómo funciona

1. El alumno paga en Whop con su correo.
2. Whop avisa a la función `whop-webhook`, que guarda la suscripción como activa.
3. El alumno entra en `/curso/` con su correo (le llega un enlace, sin contraseña).
4. Si la suscripción está activa, ve las lecciones; si no, ve la pantalla de pago.
5. Si cancela o no paga, Whop avisa y el acceso se cierra solo.

Seguridad: las lecciones, los videos y las preguntas solo se pueden leer con la suscripción activa (Row Level Security). Las respuestas correctas nunca llegan al navegador: el quiz se corrige en el servidor (`submit_quiz`).

## Puesta en marcha (una sola vez)

1. **Supabase**: crear un proyecto nuevo → SQL Editor → ejecutar `backend/schema.sql` y luego el archivo de contenido (`seed.sql`, que se guarda fuera del repositorio porque incluye las respuestas).
2. **Auth**: Authentication → URL Configuration → Site URL `https://dkacademy.online/curso/`. Activar el inicio de sesión por correo (Magic Link).
3. **Whop**: crear el producto "Curso Básico DK" con un plan de $70/mes. Copiar el enlace de pago.
4. **Webhook**: desplegar `backend/functions/whop-webhook` con `--no-verify-jwt`, guardar `WHOP_WEBHOOK_SECRET` y registrar la URL de la función en Whop (eventos `membership.activated` y `membership.deactivated`).
5. **Recordatorios** (opcional): cuenta en Resend con el dominio verificado, desplegar `backend/functions/recordatorios`, guardar `RESEND_API_KEY` y programarla a diario con pg_cron.
6. **Configurar** `curso/index.html` → bloque `CONFIG`: `SUPABASE_URL`, `SUPABASE_ANON_KEY` (es pública, se puede publicar) y `WHOP_CHECKOUT_URL`.
7. **Videos**: subirlos a Bunny Stream o Vimeo (privados, con restricción de dominio a dkacademy.online) y pegar la URL de inserción en la columna `video_url` de cada lección.

Mientras `SUPABASE_URL` esté vacío, `/curso/` muestra una pantalla de "Muy pronto".

## Reglas del curso

- 8 módulos, 32 lecciones, 5 preguntas por módulo.
- Un módulo se desbloquea al aprobar el quiz del anterior con 80 % (4 de 5).
- El quiz se habilita al marcar como vistas todas las lecciones del módulo.
- Inicio: siguiente lección, progreso, racha de días, repaso de 1 minuto con una pregunta de módulos aprobados y un recordatorio con la idea clave de una lección vista.
- Al terminar: certificado con el nombre del alumno y oferta del DK Trading Room y la Mentoría 1:1.
