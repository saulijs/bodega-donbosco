-- ============================================================
-- ESQUEMA DEFINITIVO: Sistema de Gestión de Bodega
-- Seguro de ejecutar las veces que sea necesario: no dará error
-- de "ya existe", sin importar cuántas veces lo corras.
-- Pega esto COMPLETO en Supabase → SQL Editor → New query → Run
-- ============================================================

create extension if not exists pgcrypto;

-- ---------- Tablas ----------
create table if not exists public.config (
  id boolean primary key default true,
  nombre text not null default 'Mi Bodega',
  logo text,
  admin_exists boolean not null default false,
  constraint config_singleton check (id = true)
);

insert into public.config (id, nombre, admin_exists)
values (true, 'Mi Bodega', false)
on conflict (id) do nothing;

create table if not exists public.admins (
  id uuid primary key references auth.users(id) on delete cascade,
  cedula text unique not null,
  nombre text not null,
  rol text not null default 'admin' check (rol in ('admin','superadmin')),
  fecha_registro timestamptz not null default now()
);

-- Si la tabla admins ya existía de una versión anterior sin la columna "rol":
alter table public.admins add column if not exists rol text not null default 'admin';
alter table public.admins drop constraint if exists admins_rol_check;
alter table public.admins add constraint admins_rol_check check (rol in ('admin','superadmin'));

create table if not exists public.personas (
  id uuid primary key default gen_random_uuid(),
  nombre text not null,
  documento text,
  telefono text,
  area text,
  created_at timestamptz not null default now()
);

create table if not exists public.articulos (
  id uuid primary key default gen_random_uuid(),
  nombre text not null,
  marca text,
  modelo text,
  serie text,
  fecha_ingreso date,
  estado text not null default 'Disponible'
    check (estado in ('Disponible','Prestado','Mantenimiento','Baja')),
  prestado_a text,
  created_at timestamptz not null default now()
);

create table if not exists public.transacciones (
  id uuid primary key default gen_random_uuid(),
  tipo text not null check (tipo in ('Préstamo','Devolución')),
  articulo_id uuid references public.articulos(id) on delete set null,
  articulo_nombre text,
  persona_nombre text,
  custodio_nombre text,
  custodio_cedula text,
  fecha text,
  hora text,
  ts bigint,
  condicion text,
  observaciones text,
  created_at timestamptz not null default now()
);

-- Si la tabla transacciones ya existía de una versión anterior con la
-- restricción de "tipo" desactualizada (ej. sin tildes o con otro texto):
alter table public.transacciones drop constraint if exists transacciones_tipo_check;
alter table public.transacciones add constraint transacciones_tipo_check check (tipo in ('Préstamo','Devolución'));

create table if not exists public.accesos (
  id uuid primary key default gen_random_uuid(),
  cedula text,
  nombre text,
  fecha text,
  hora text,
  ts bigint,
  created_at timestamptz not null default now()
);

create table if not exists public.alumnos (
  id uuid primary key default gen_random_uuid(),
  nombre text not null,
  curso text,
  paralelo text,
  nivel text,
  created_at timestamptz not null default now()
);
alter table public.alumnos drop constraint if exists alumnos_unico;
alter table public.alumnos add constraint alumnos_unico unique (nombre, curso, paralelo, nivel);

create sequence if not exists public.cobros_numero_recibo_seq start 1;

create table if not exists public.cobros (
  id uuid primary key default gen_random_uuid(),
  numero_recibo bigint not null default nextval('public.cobros_numero_recibo_seq'),
  fecha text,
  hora text,
  ts bigint,
  alumno_id uuid references public.alumnos(id) on delete set null,
  alumno_nombre text not null,
  curso text,
  paralelo text,
  nivel text,
  valor numeric(10,2) not null,
  valor_letras text,
  concepto text,
  custodio_nombre text,
  custodio_cedula text,
  created_at timestamptz not null default now()
);
alter table public.cobros drop constraint if exists cobros_numero_recibo_key;
alter table public.cobros add constraint cobros_numero_recibo_key unique (numero_recibo);
grant usage, select on sequence public.cobros_numero_recibo_seq to anon, authenticated;

create table if not exists public.mensajes_chat (
  id uuid primary key default gen_random_uuid(),
  autor_cedula text,
  autor_nombre text,
  mensaje text not null,
  fecha text,
  hora text,
  ts bigint,
  created_at timestamptz not null default now()
);

-- Habilita la replicación en vivo (Realtime) para esta tabla; seguro de
-- volver a correr, no falla si ya estaba habilitada.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'mensajes_chat'
  ) then
    alter publication supabase_realtime add table public.mensajes_chat;
  end if;
end $$;

-- ---------- Funciones auxiliares (evitan recursión infinita en RLS) ----------
create or replace function public.is_admin()
returns boolean
language sql security definer set search_path = public stable
as $$ select exists (select 1 from public.admins a where a.id = auth.uid()); $$;
grant execute on function public.is_admin() to anon, authenticated;

create or replace function public.is_superadmin()
returns boolean
language sql security definer set search_path = public stable
as $$ select exists (select 1 from public.admins a where a.id = auth.uid() and a.rol = 'superadmin'); $$;
grant execute on function public.is_superadmin() to anon, authenticated;

create or replace function public.admins_count()
returns bigint
language sql security definer set search_path = public stable
as $$ select count(*) from public.admins; $$;
grant execute on function public.admins_count() to anon, authenticated;

create or replace function public.email_by_cedula(p_cedula text)
returns text
language sql security definer set search_path = public
as $$
  select au.email from public.admins a join auth.users au on au.id = a.id
  where a.cedula = p_cedula limit 1;
$$;
grant execute on function public.email_by_cedula(text) to anon, authenticated;

-- ---------- Seguridad (RLS) ----------
alter table public.config enable row level security;
alter table public.admins enable row level security;
alter table public.personas enable row level security;
alter table public.articulos enable row level security;
alter table public.transacciones enable row level security;
alter table public.accesos enable row level security;
alter table public.alumnos enable row level security;
alter table public.cobros enable row level security;
alter table public.mensajes_chat enable row level security;

drop policy if exists "config_select_publico" on public.config;
create policy "config_select_publico" on public.config for select using (true);

drop policy if exists "config_insert_update_admins" on public.config;
create policy "config_insert_update_admins" on public.config
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists "admins_insert" on public.admins;
create policy "admins_insert" on public.admins
  for insert with check (public.admins_count() = 0 or public.is_superadmin());

drop policy if exists "admins_select" on public.admins;
create policy "admins_select" on public.admins for select using (public.is_admin());

drop policy if exists "admins_update" on public.admins;
create policy "admins_update" on public.admins for update using (public.is_superadmin());

drop policy if exists "admins_delete" on public.admins;
create policy "admins_delete" on public.admins for delete using (public.is_superadmin());

-- Personas, artículos y alumnos: cualquier admin puede ver/crear/editar,
-- pero solo el superadministrador puede borrar.
drop policy if exists "personas_admins" on public.personas;
drop policy if exists "personas_select" on public.personas;
drop policy if exists "personas_insert" on public.personas;
drop policy if exists "personas_update" on public.personas;
drop policy if exists "personas_delete" on public.personas;
create policy "personas_select" on public.personas for select using (public.is_admin());
create policy "personas_insert" on public.personas for insert with check (public.is_admin());
create policy "personas_update" on public.personas for update using (public.is_admin()) with check (public.is_admin());
create policy "personas_delete" on public.personas for delete using (public.is_superadmin());

drop policy if exists "articulos_admins" on public.articulos;
drop policy if exists "articulos_select" on public.articulos;
drop policy if exists "articulos_insert" on public.articulos;
drop policy if exists "articulos_update" on public.articulos;
drop policy if exists "articulos_delete" on public.articulos;
create policy "articulos_select" on public.articulos for select using (public.is_admin());
create policy "articulos_insert" on public.articulos for insert with check (public.is_admin());
create policy "articulos_update" on public.articulos for update using (public.is_admin()) with check (public.is_admin());
create policy "articulos_delete" on public.articulos for delete using (public.is_superadmin());

drop policy if exists "alumnos_admins" on public.alumnos;
drop policy if exists "alumnos_select" on public.alumnos;
drop policy if exists "alumnos_insert" on public.alumnos;
drop policy if exists "alumnos_update" on public.alumnos;
drop policy if exists "alumnos_delete" on public.alumnos;
create policy "alumnos_select" on public.alumnos for select using (public.is_admin());
create policy "alumnos_insert" on public.alumnos for insert with check (public.is_admin());
create policy "alumnos_update" on public.alumnos for update using (public.is_admin()) with check (public.is_admin());
create policy "alumnos_delete" on public.alumnos for delete using (public.is_superadmin());

-- Historiales (transacciones, accesos, cobros): cualquier admin puede ver/crear
-- (se generan durante la operación normal), pero solo el superadministrador
-- puede borrar un registro puntual.
drop policy if exists "transacciones_admins" on public.transacciones;
drop policy if exists "transacciones_select" on public.transacciones;
drop policy if exists "transacciones_insert" on public.transacciones;
drop policy if exists "transacciones_delete" on public.transacciones;
create policy "transacciones_select" on public.transacciones for select using (public.is_admin());
create policy "transacciones_insert" on public.transacciones for insert with check (public.is_admin());
create policy "transacciones_delete" on public.transacciones for delete using (public.is_superadmin());

drop policy if exists "accesos_admins" on public.accesos;
drop policy if exists "accesos_select" on public.accesos;
drop policy if exists "accesos_insert" on public.accesos;
drop policy if exists "accesos_delete" on public.accesos;
create policy "accesos_select" on public.accesos for select using (public.is_admin());
create policy "accesos_insert" on public.accesos for insert with check (public.is_admin());
create policy "accesos_delete" on public.accesos for delete using (public.is_superadmin());

drop policy if exists "cobros_admins" on public.cobros;
drop policy if exists "cobros_select" on public.cobros;
drop policy if exists "cobros_insert" on public.cobros;
drop policy if exists "cobros_delete" on public.cobros;
create policy "cobros_select" on public.cobros for select using (public.is_admin());
create policy "cobros_insert" on public.cobros for insert with check (public.is_admin());
create policy "cobros_delete" on public.cobros for delete using (public.is_superadmin());

-- Chat del equipo: cualquier admin puede leer y escribir mensajes.
-- Para borrar: el propio autor puede borrar su mensaje hasta 10 segundos
-- despues de enviarlo (medido con la hora del servidor, no la del navegador);
-- el superadministrador puede borrar cualquier mensaje en cualquier momento.
drop policy if exists "mensajes_chat_select" on public.mensajes_chat;
drop policy if exists "mensajes_chat_insert" on public.mensajes_chat;
drop policy if exists "mensajes_chat_delete" on public.mensajes_chat;
create policy "mensajes_chat_select" on public.mensajes_chat for select using (public.is_admin());
create policy "mensajes_chat_insert" on public.mensajes_chat for insert with check (public.is_admin());
create policy "mensajes_chat_delete" on public.mensajes_chat for delete using (
  public.is_superadmin()
  or (
    autor_cedula = (select a.cedula from public.admins a where a.id = auth.uid())
    and created_at > now() - interval '10 seconds'
  )
);

-- ============================================================
-- LISTO. Este script es seguro de volver a correr cuando quieras.
-- ============================================================
