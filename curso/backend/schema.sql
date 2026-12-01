-- =====================================================================
-- DK Academy · Curso Básico · Esquema Supabase
-- Ejecutar una vez en: Supabase → SQL Editor → New query → Run
-- =====================================================================

-- Perfiles de alumnos (1:1 con auth.users)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text unique,
  nombre text,
  recordatorios boolean not null default true,
  ultima_actividad timestamptz default now(),
  creado timestamptz default now()
);

-- Suscripciones (las escribe el webhook de pagos, nunca el alumno)
create table if not exists public.memberships (
  id bigserial primary key,
  email text not null,
  user_id uuid references auth.users(id) on delete set null,
  status text not null check (status in ('active','canceled','past_due','expired')),
  provider text not null default 'whop',
  provider_membership_id text unique,
  current_period_end timestamptz,
  actualizado timestamptz default now()
);
create index if not exists memberships_email_idx on public.memberships (lower(email));

-- Contenido
create table if not exists public.modules (
  id int primary key,
  orden int not null,
  titulo text not null,
  descripcion text
);
create table if not exists public.lessons (
  id int primary key,
  module_id int not null references public.modules(id) on delete cascade,
  orden int not null,
  titulo text not null,
  minutos int default 10,
  video_url text,            -- URL privada (Bunny Stream / Vimeo). Solo visible para miembros activos.
  resumen text,
  puntos jsonb default '[]',
  clave text
);
create table if not exists public.quiz_questions (
  id int primary key,
  module_id int not null references public.modules(id) on delete cascade,
  orden int not null,
  pregunta text not null,
  opciones jsonb not null,
  correcta int not null,     -- nunca se expone al cliente (ver vista quiz_publico)
  explicacion text
);

-- Progreso
create table if not exists public.lesson_progress (
  user_id uuid references auth.users(id) on delete cascade,
  lesson_id int references public.lessons(id) on delete cascade,
  completado timestamptz default now(),
  primary key (user_id, lesson_id)
);
create table if not exists public.quiz_attempts (
  id bigserial primary key,
  user_id uuid references auth.users(id) on delete cascade,
  module_id int references public.modules(id) on delete cascade,
  aciertos int not null,
  total int not null,
  aprobado boolean not null,
  creado timestamptz default now()
);

-- ---------------------------------------------------------------------
-- Funciones
-- ---------------------------------------------------------------------
create or replace function public.has_active_membership(uid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from memberships m
    join auth.users u on lower(u.email) = lower(m.email)
    where u.id = uid and m.status = 'active'
      and (m.current_period_end is null or m.current_period_end > now())
  );
$$;

-- Crear perfil al registrarse
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into profiles (id, email) values (new.id, new.email) on conflict do nothing;
  update memberships set user_id = new.id where lower(email) = lower(new.email);
  return new;
end; $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Preguntas sin la respuesta correcta (lo que ve el alumno)
create or replace view public.quiz_publico with (security_invoker = true) as
  select id, module_id, orden, pregunta, opciones from public.quiz_questions;
grant select on public.quiz_publico to authenticated;

-- Corrección del quiz en el servidor. answers = [{"id":12,"opcion":1}, ...]
create or replace function public.submit_quiz(p_module int, answers jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  total int; ok int := 0; detalle jsonb := '[]'; q record; elegida int;
  aprobado boolean;
begin
  if uid is null or not has_active_membership(uid) then
    raise exception 'Suscripción no activa';
  end if;
  select count(*) into total from quiz_questions where module_id = p_module;
  for q in select * from quiz_questions where module_id = p_module order by orden loop
    select (a->>'opcion')::int into elegida from jsonb_array_elements(answers) a where (a->>'id')::int = q.id;
    if elegida = q.correcta then ok := ok + 1; end if;
    detalle := detalle || jsonb_build_object('id', q.id, 'correcta', q.correcta, 'elegida', elegida, 'explicacion', q.explicacion);
  end loop;
  aprobado := total > 0 and ok * 100 >= total * 80;
  insert into quiz_attempts (user_id, module_id, aciertos, total, aprobado) values (uid, p_module, ok, total, aprobado);
  update profiles set ultima_actividad = now() where id = uid;
  return jsonb_build_object('aciertos', ok, 'total', total, 'aprobado', aprobado, 'detalle', detalle);
end; $$;
grant execute on function public.submit_quiz(int, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- Seguridad (RLS)
-- ---------------------------------------------------------------------
alter table public.profiles        enable row level security;
alter table public.memberships     enable row level security;
alter table public.modules         enable row level security;
alter table public.lessons         enable row level security;
alter table public.quiz_questions  enable row level security;
alter table public.lesson_progress enable row level security;
alter table public.quiz_attempts   enable row level security;

drop policy if exists "perfil propio" on public.profiles;
create policy "perfil propio" on public.profiles for all using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "ver mi membresia" on public.memberships;
create policy "ver mi membresia" on public.memberships for select
  using (lower(email) = lower(auth.jwt()->>'email'));

-- El temario (títulos de módulos) es público: sirve de vitrina
drop policy if exists "temario publico" on public.modules;
create policy "temario publico" on public.modules for select using (true);

-- Lecciones y preguntas: solo miembros activos
drop policy if exists "lecciones miembros" on public.lessons;
create policy "lecciones miembros" on public.lessons for select using (has_active_membership(auth.uid()));
drop policy if exists "preguntas miembros" on public.quiz_questions;
create policy "preguntas miembros" on public.quiz_questions for select using (has_active_membership(auth.uid()));
-- La columna 'correcta' no se puede leer directamente
revoke select on public.quiz_questions from anon, authenticated;
grant select (id, module_id, orden, pregunta, opciones) on public.quiz_questions to authenticated;

drop policy if exists "mi progreso" on public.lesson_progress;
create policy "mi progreso" on public.lesson_progress for all using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "mis intentos" on public.quiz_attempts;
create policy "mis intentos" on public.quiz_attempts for select using (user_id = auth.uid());

-- Repaso rápido: comprueba una sola respuesta sin registrar intento
create or replace function public.check_answer(p_question int, p_opcion int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare q record;
begin
  if auth.uid() is null or not has_active_membership(auth.uid()) then raise exception 'Suscripción no activa'; end if;
  select * into q from quiz_questions where id = p_question;
  update profiles set ultima_actividad = now() where id = auth.uid();
  return jsonb_build_object('correcta', q.correcta, 'acierto', q.correcta = p_opcion, 'explicacion', q.explicacion);
end; $$;
grant execute on function public.check_answer(int, int) to authenticated;

-- Marcar lección vista también actualiza la actividad (para los recordatorios)
create or replace function public.touch_activity() returns trigger language plpgsql security definer set search_path = public as $$
begin update profiles set ultima_actividad = now() where id = new.user_id; return new; end; $$;
drop trigger if exists lesson_progress_touch on public.lesson_progress;
create trigger lesson_progress_touch after insert on public.lesson_progress for each row execute function public.touch_activity();

-- =====================================================================
-- ACCESO MANUAL MENSUAL (Chris verifica el pago y da 30 días de acceso)
-- =====================================================================
alter table public.memberships add column if not exists nota text;
alter table public.memberships add column if not exists otorgado_por text;
alter table public.memberships drop constraint if exists memberships_status_check;
alter table public.memberships add constraint memberships_status_check check (status in ('active','canceled','past_due','expired'));
create unique index if not exists memberships_manual_email on public.memberships (lower(email)) where provider = 'manual';

create table if not exists public.admins (email text primary key);
alter table public.admins enable row level security;
-- (sin políticas: nadie la lee desde el navegador; se gestiona desde el SQL Editor)

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where lower(email) = lower(auth.jwt()->>'email'));
$$;
grant execute on function public.is_admin() to authenticated;

-- Lista de alumnos para el panel (solo admins)
create or replace function public.admin_alumnos()
returns table (email text, nombre text, status text, vence timestamptz, nota text,
               lecciones int, modulos int, ultima_actividad timestamptz, registrado boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Solo administradores'; end if;
  return query
  select coalesce(m.email, p.email)::text,
         p.nombre,
         case when m.id is null then 'sin_acceso'
              when m.status = 'active' and (m.current_period_end is null or m.current_period_end > now()) then 'activo'
              when m.status = 'canceled' then 'revocado'
              else 'vencido' end::text,
         m.current_period_end, m.nota,
         (select count(*)::int from lesson_progress lp where lp.user_id = p.id),
         (select count(distinct qa.module_id)::int from quiz_attempts qa where qa.user_id = p.id and qa.aprobado),
         p.ultima_actividad,
         p.id is not null
  from (select * from memberships where provider = 'manual') m
  full outer join profiles p on lower(p.email) = lower(m.email)
  order by m.current_period_end nulls last;
end; $$;
grant execute on function public.admin_alumnos() to authenticated;

-- Dar o renovar acceso: suma días desde hoy o desde el vencimiento actual si aún no venció
create or replace function public.admin_dar_acceso(p_email text, p_dias int default 30, p_nota text default null)
returns timestamptz language plpgsql security definer set search_path = public as $$
declare actual timestamptz; nuevo timestamptz; e text := lower(trim(p_email));
begin
  if not is_admin() then raise exception 'Solo administradores'; end if;
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Correo no válido'; end if;
  select current_period_end into actual from memberships where provider = 'manual' and lower(email) = e and status = 'active';
  nuevo := greatest(coalesce(actual, now()), now()) + make_interval(days => p_dias);
  insert into memberships (email, user_id, status, provider, current_period_end, nota, otorgado_por, actualizado)
  values (e, (select id from auth.users where lower(email) = e), 'active', 'manual', nuevo, p_nota, auth.jwt()->>'email', now())
  on conflict (lower(email)) where provider = 'manual'
  do update set status = 'active', current_period_end = nuevo,
                nota = coalesce(excluded.nota, memberships.nota), otorgado_por = excluded.otorgado_por, actualizado = now();
  return nuevo;
end; $$;
grant execute on function public.admin_dar_acceso(text, int, text) to authenticated;

create or replace function public.admin_revocar(p_email text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Solo administradores'; end if;
  update memberships set status = 'canceled', current_period_end = now(), actualizado = now()
  where provider = 'manual' and lower(email) = lower(trim(p_email));
end; $$;
grant execute on function public.admin_revocar(text) to authenticated;

-- Fecha de vencimiento propia (para el aviso "te quedan X días")
create or replace function public.mi_acceso()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('status', m.status, 'vence', m.current_period_end)
  from memberships m where lower(m.email) = lower(auth.jwt()->>'email')
  order by m.current_period_end desc nulls last limit 1;
$$;
grant execute on function public.mi_acceso() to authenticated;

-- Los administradores ven todo el curso sin necesitar suscripción
create or replace function public.has_active_membership(uid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from memberships m
    join auth.users u on lower(u.email) = lower(m.email)
    where u.id = uid and m.status = 'active'
      and (m.current_period_end is null or m.current_period_end > now())
  ) or exists (
    select 1 from admins a join auth.users u on lower(u.email) = lower(a.email) where u.id = uid
  );
$$;
