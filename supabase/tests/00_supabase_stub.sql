-- Lo mínimo de Supabase que schema.sql necesita, para probarlo en un PostgreSQL normal.
-- En Supabase esto ya existe: este fichero solo se usa en los tests (scripts/test-db.sh y CI).
--
-- auth.uid() lee el usuario de la variable de sesión request.jwt.claim.sub, que es lo que
-- PostgREST rellena a partir del JWT. Los tests cambian de usuario con:
--   set role authenticated; set request.jwt.claim.sub = '<uuid>';

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
end;
$$;

create schema if not exists auth;

create table if not exists auth.users (
  id uuid primary key default gen_random_uuid(),
  email text unique,
  raw_user_meta_data jsonb not null default '{}'
);

create or replace function auth.uid()
returns uuid
language sql
stable
as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;

grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
