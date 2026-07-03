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

create table if not exists public.accesos (
  id uuid primary key default gen_random_uuid(),
  cedula text,
  nombre text,
  fecha text,
  hora text,
  ts bigint,
  created_at timestamptz not null default now()
);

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

drop policy if exists "personas_admins" on public.personas;
create policy "personas_admins" on public.personas
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists "articulos_admins" on public.articulos;
create policy "articulos_admins" on public.articulos
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists "transacciones_admins" on public.transacciones;
create policy "transacciones_admins" on public.transacciones
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists "accesos_admins" on public.accesos;
create policy "accesos_admins" on public.accesos
  for all using (public.is_admin()) with check (public.is_admin());

-- ============================================================
-- LISTO. Este script es seguro de volver a correr cuando quieras.
-- ============================================================
