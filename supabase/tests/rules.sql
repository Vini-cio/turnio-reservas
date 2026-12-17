-- Tests de la base de datos: reglas R1–R8, RLS y permisos, ejecutados contra schema.sql.
-- Se ejecuta con psql -v ON_ERROR_STOP=1: el primer fallo para todo con un mensaje claro.

\set QUIET on
\set ON_ERROR_STOP on

create schema if not exists tests;
grant usage on schema tests to anon, authenticated;

-- La sentencia debe fallar con el SQLSTATE indicado.
create or replace function tests.fails(p_sql text, p_sqlstate text)
returns void
language plpgsql
as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlstate <> p_sqlstate then
      raise exception 'esperaba % y llegó % (%) en: %', p_sqlstate, sqlstate, sqlerrm, p_sql;
    end if;
    return;
  end;
  raise exception 'esperaba el error % pero funcionó: %', p_sqlstate, p_sql;
end;
$$;

-- La consulta debe devolver exactamente p_expected filas.
create or replace function tests.rows(p_sql text, p_expected bigint)
returns void
language plpgsql
as $$
declare
  v_count bigint;
begin
  execute format('select count(*) from (%s) as q', p_sql) into v_count;
  if v_count <> p_expected then
    raise exception 'esperaba % filas y hay % en: %', p_expected, v_count, p_sql;
  end if;
end;
$$;

grant execute on all functions in schema tests to anon, authenticated;

-- Solo se ven los \echo con el nombre de cada test; el resultado de las consultas se descarta.
\o /dev/null

-- Usuarios: un profesional, otro profesional y dos clientes (el trigger crea sus perfiles).
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'laura@test', '{"full_name": "Laura", "role": "provider"}'),
  ('00000000-0000-0000-0000-0000000000a2', 'pedro@test', '{"full_name": "Pedro", "role": "provider"}'),
  ('00000000-0000-0000-0000-0000000000c1', 'ana@test',   '{"full_name": "Ana"}'),
  ('00000000-0000-0000-0000-0000000000c2', 'luis@test',  '{"full_name": "Luis", "role": "admin"}');

\set laura 'reset role; set request.jwt.claim.sub = ''00000000-0000-0000-0000-0000000000a1''; set role authenticated;'
\set pedro 'reset role; set request.jwt.claim.sub = ''00000000-0000-0000-0000-0000000000a2''; set role authenticated;'
\set ana   'reset role; set request.jwt.claim.sub = ''00000000-0000-0000-0000-0000000000c1''; set role authenticated;'
\set luis  'reset role; set request.jwt.claim.sub = ''00000000-0000-0000-0000-0000000000c2''; set role authenticated;'
\set anon  'reset role; set request.jwt.claim.sub = ''''; set role anon;'
\set admin 'reset role; set request.jwt.claim.sub = '''';'

\echo registro: el rol solo puede ser provider o client
select tests.rows($$select 1 from public.profiles where role = 'provider'$$, 2);
select tests.rows($$select 1 from public.profiles where id = '00000000-0000-0000-0000-0000000000c2' and role = 'client'$$, 1);

\echo R1: nombre, duración y precio del servicio
:laura
select tests.fails($$insert into public.services (name, duration_min, price_cents) values ('X', 30, 1000)$$, '23514');
select tests.fails($$insert into public.services (name, duration_min, price_cents) values ('Corte', 10, 1000)$$, '23514');
select tests.fails($$insert into public.services (name, duration_min, price_cents) values ('Corte', 32, 1000)$$, '23514');
select tests.fails($$insert into public.services (name, duration_min, price_cents) values ('Corte', 30, -1)$$, '23514');
insert into public.services (id, name, duration_min, price_cents)
  values ('00000000-0000-0000-0000-00000000005a', 'Corte de pelo', 30, 1500);

\echo un cliente no puede crear servicios ni hacerse pasar por un profesional
:ana
select tests.fails($$insert into public.services (name, duration_min, price_cents) values ('Corte', 30, 1000)$$, '42501');
:pedro
select tests.fails($$insert into public.services (provider_id, name, duration_min, price_cents) values ('00000000-0000-0000-0000-0000000000a1', 'Corte', 30, 1000)$$, '42501');

\echo la duración de un servicio no se puede cambiar
:laura
select tests.fails($$update public.services set duration_min = 60 where id = '00000000-0000-0000-0000-00000000005a'$$, 'TUS01');

\echo R2: no se publican huecos en el pasado
select tests.fails($$insert into public.slots (service_id, starts_at) values ('00000000-0000-0000-0000-00000000005a', now() - interval '1 hour')$$, 'TUR02');

\echo el fin del hueco lo calcula la base de datos con la duración del servicio
insert into public.slots (id, service_id, starts_at, ends_at) values
  ('00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-00000000005a', date_trunc('hour', now()) + interval '1 day', now());
select tests.rows($$select 1 from public.slots where id = '00000000-0000-0000-0000-0000000005a1' and ends_at = starts_at + interval '30 minutes'$$, 1);

\echo R3: los huecos de un profesional no se solapan (pero sí pueden ir seguidos)
select tests.fails($$insert into public.slots (service_id, starts_at) values ('00000000-0000-0000-0000-00000000005a', date_trunc('hour', now()) + interval '1 day 15 minutes')$$, 'TUR03');
insert into public.slots (id, service_id, starts_at) values
  ('00000000-0000-0000-0000-0000000005a2', '00000000-0000-0000-0000-00000000005a', date_trunc('hour', now()) + interval '1 day 30 minutes'),
  ('00000000-0000-0000-0000-0000000005a3', '00000000-0000-0000-0000-00000000005a', date_trunc('hour', now()) + interval '2 days'),
  ('00000000-0000-0000-0000-0000000005a4', '00000000-0000-0000-0000-00000000005a', date_trunc('hour', now()) + interval '3 days'),
  ('00000000-0000-0000-0000-0000000005a5', '00000000-0000-0000-0000-00000000005a', now() + interval '1 hour');

\echo un profesional no puede publicar huecos con el servicio de otro
:pedro
select tests.fails($$insert into public.slots (service_id, starts_at) values ('00000000-0000-0000-0000-00000000005a', now() + interval '5 days')$$, 'TUP02');

\echo las reservas solo se crean con book_slot
:ana
select tests.fails($$insert into public.bookings (slot_id, client_id) values ('00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000000c1')$$, '42501');

\echo R5: no se reserva un hueco propio ni uno pasado
:laura
select tests.fails($$select public.book_slot('00000000-0000-0000-0000-0000000005a1')$$, 'TUR05');
:admin
set session_replication_role = replica;  -- sin triggers: un hueco que ya pasó
insert into public.slots (id, provider_id, service_id, starts_at, ends_at) values
  ('00000000-0000-0000-0000-0000000005a0', '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000005a',
   now() - interval '1 day', now() - interval '1 day' + interval '30 minutes');
set session_replication_role = origin;
:ana
select tests.fails($$select public.book_slot('00000000-0000-0000-0000-0000000005a0')$$, 'TUR05');

\echo R4: un hueco solo admite una reserva confirmada
select public.book_slot('00000000-0000-0000-0000-0000000005a1');
:luis
select tests.fails($$select public.book_slot('00000000-0000-0000-0000-0000000005a1')$$, 'TUR04');

\echo R6: como máximo 3 reservas futuras confirmadas por cliente
:ana
select public.book_slot('00000000-0000-0000-0000-0000000005a2');
select public.book_slot('00000000-0000-0000-0000-0000000005a5');
select tests.fails($$select public.book_slot('00000000-0000-0000-0000-0000000005a3')$$, 'TUR06');

\echo RLS: cada cliente ve solo sus reservas; el profesional ve las de sus huecos
select tests.rows($$select 1 from public.bookings$$, 3);
:luis
select tests.rows($$select 1 from public.bookings$$, 0);
:pedro
select tests.rows($$select 1 from public.bookings$$, 0);
:laura
select tests.rows($$select 1 from public.bookings$$, 3);
select tests.rows($$select 1 from public.profiles where id = '00000000-0000-0000-0000-0000000000c1'$$, 1);
select tests.rows($$select 1 from public.profiles where id = '00000000-0000-0000-0000-0000000000c2'$$, 0);

\echo anónimo: ve profesionales, servicios y huecos libres; nada de clientes ni reservas
:anon
select tests.rows($$select 1 from public.profiles$$, 2);
select tests.rows($$select 1 from public.services$$, 1);
select tests.rows($$select 1 from public.free_slots('00000000-0000-0000-0000-0000000000a1')$$, 2);
select tests.fails($$select 1 from public.bookings$$, '42501');
select tests.fails($$select public.book_slot('00000000-0000-0000-0000-0000000005a3')$$, '42501');

\echo nadie cambia su rol ni edita perfiles ajenos
:ana
select tests.fails($$update public.profiles set role = 'provider' where id = '00000000-0000-0000-0000-0000000000c1'$$, '42501');
update public.profiles set full_name = 'Hackeada' where id = '00000000-0000-0000-0000-0000000000a1';
update public.profiles set full_name = 'Ana María' where id = '00000000-0000-0000-0000-0000000000c1';
:admin
select tests.rows($$select 1 from public.profiles where full_name = 'Laura'$$, 1);
select tests.rows($$select 1 from public.profiles where full_name = 'Ana María'$$, 1);

\echo R7: el cliente cancela hasta 2 h antes; el profesional, siempre
:ana
select tests.fails($$select public.cancel_booking((select id from public.bookings where slot_id = '00000000-0000-0000-0000-0000000005a5'))$$, 'TUR07');
select public.cancel_booking((select id from public.bookings where slot_id = '00000000-0000-0000-0000-0000000005a2'));
select tests.fails($$select public.cancel_booking((select id from public.bookings where slot_id = '00000000-0000-0000-0000-0000000005a2'))$$, 'TUC01');
:luis
select tests.fails($$select public.cancel_booking('00000000-0000-0000-0000-000000000000')$$, 'TUN02');
:laura
select public.cancel_booking((select id from public.bookings where slot_id = '00000000-0000-0000-0000-0000000005a5'));

\echo R6 cuenta solo las reservas confirmadas: tras cancelar, Ana puede volver a reservar
:ana
select public.book_slot('00000000-0000-0000-0000-0000000005a3');

\echo R8: no se borra un hueco con reserva confirmada (tampoco borrando su servicio)
:laura
select tests.fails($$delete from public.slots where id = '00000000-0000-0000-0000-0000000005a1'$$, 'TUR08');
select tests.fails($$delete from public.services where id = '00000000-0000-0000-0000-00000000005a'$$, 'TUR08');
delete from public.slots where id = '00000000-0000-0000-0000-0000000005a2';
select tests.rows($$select 1 from public.slots where id = '00000000-0000-0000-0000-0000000005a2'$$, 0);

\echo un profesional no borra huecos de otro
:pedro
delete from public.slots where id = '00000000-0000-0000-0000-0000000005a4';
:admin
select tests.rows($$select 1 from public.slots where id = '00000000-0000-0000-0000-0000000005a4'$$, 1);

\echo
\echo todos los tests de la base de datos pasan
