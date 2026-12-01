# Curso Básico DK · plataforma

Área de alumnos en `dkacademy.online/curso/`. Acceso de 30 días por $70 que Chris activa a mano tras verificar el pago. Cuentas, progreso y quizzes en Supabase.

## Cómo funciona

1. El alumno paga (ACH, wire, IBAN o cripto) y envía el comprobante y su correo por Telegram a @CMDKTRADING.
2. Chris entra a `/curso/` con su cuenta de administrador → botón **Panel** → escribe el correo del alumno → **Dar acceso** (30 días).
3. El alumno entra en `/curso/` con su correo: la primera vez recibe un enlace de acceso y luego puede crear una contraseña en su perfil. Cada alumno tiene su cuenta y su progreso privados.
4. Cinco días antes de vencer ve un aviso en el curso; tres días antes le llega un correo (si los recordatorios están activos).
5. Al vencer, el acceso se cierra solo y el alumno ve la pantalla de renovación. Su progreso queda guardado.
6. Para renovar, Chris pulsa **+30 días**: si aún no había vencido, los días se suman a los que le quedaban.

Seguridad: las lecciones, los videos y las preguntas solo se pueden leer con acceso activo (Row Level Security). Las respuestas correctas nunca llegan al navegador: el quiz se corrige en el servidor (`submit_quiz`). Solo los correos de la tabla `admins` pueden usar el panel.

## Puesta en marcha (una sola vez)

1. **Supabase**: crear un proyecto → SQL Editor → ejecutar `backend/schema.sql` y luego el archivo de contenido (`seed.sql`, guardado fuera del repositorio porque incluye las respuestas).
2. **Administrador**: en el SQL Editor, `insert into admins values ('tu-correo@ejemplo.com');`
3. **Auth**: Authentication → URL Configuration → Site URL `https://dkacademy.online/curso/`. Dejar activos Email (Magic Link) y contraseña.
4. **Configurar** `curso/index.html` → bloque `CONFIG`: `SUPABASE_URL` y `SUPABASE_ANON_KEY` (es pública, se puede publicar).
5. **Videos**: subirlos a Bunny Stream o Vimeo (privados, con restricción de dominio a dkacademy.online) y pegar la URL de inserción en la columna `video_url` de cada lección.
6. **Correos** (opcional): cuenta en Resend con el dominio verificado, desplegar `backend/functions/recordatorios`, guardar `RESEND_API_KEY` y programarla a diario con pg_cron. Envía el recordatorio de estudio y el aviso de vencimiento.

Mientras `SUPABASE_URL` esté vacío, `/curso/` muestra una pantalla de "Muy pronto".

`backend/functions/whop-webhook` queda como opción por si en el futuro se automatiza el cobro con tarjeta.

## Reglas del curso

- 8 módulos, 32 lecciones, 5 preguntas por módulo.
- Un módulo se desbloquea al aprobar el quiz del anterior con 80 % (4 de 5).
- El quiz se habilita al marcar como vistas todas las lecciones del módulo.
- Inicio: siguiente lección, progreso, racha de días, repaso de 1 minuto y un recordatorio con la idea clave de una lección vista.
- Al terminar: certificado con el nombre del alumno y oferta del DK Trading Room y la Mentoría 1:1.
