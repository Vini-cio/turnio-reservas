-- Turnio — datos de la demo pública, regenerados cada noche.
--
-- Uso (una vez, en el SQL Editor de Supabase, después de schema.sql):
--   1. Ejecuta este fichero entero. Crea public.reset_demo_data(), la programa con pg_cron
--      cada noche a las 04:00 UTC y la ejecuta ya una vez.
--   2. Si pg_cron no está activado, el paso de programación avisa: actívalo en
--      Database → Extensions → pg_cron y vuelve a ejecutar el fichero.
--
-- La función solo toca a los dos usuarios de prueba (profesional@ y cliente@turnio-demo.com):
-- les devuelve el nombre, borra sus servicios, huecos y reservas (también las que otros
-- visitantes hayan hecho en sus huecos) y crea de nuevo servicios y huecos para los próximos
-- 7 días, con dos citas futuras y una pasada para el cliente. Si los usuarios no existen, no hace nada.

create or replace function public.reset_demo_data()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_provider uuid := (select id from auth.users where email = 'profesional@turnio-demo.com');
  v_client uuid := (select id from auth.users where email = 'cliente@turnio-demo.com');
  v_corte uuid;
  v_barba uuid;
  v_tinte uuid;
  v_day date;
  v_start timestamptz;
  v_service uuid;
  v_past_slot uuid;
  v_plan constant text[] := array['10:00', '11:00', '12:30', '16:00', '17:30'];
  v_days integer := 0;
  i integer;
begin
  if v_provider is null or v_client is null then
    raise notice 'Usuarios de prueba no encontrados: no se cambia nada.';
    return;
  end if;

  update public.profiles set full_name = 'Laura Peluquería', role = 'provider' where id = v_provider;
  update public.profiles set full_name = 'Carlos Ruiz', role = 'client' where id = v_client;

  delete from public.bookings
  where client_id = v_client
     or slot_id in (select id from public.slots where provider_id = v_provider);
  delete from public.slots where provider_id = v_provider;
  delete from public.services where provider_id = v_provider;

  insert into public.services (provider_id, name, duration_min, price_cents)
    values (v_provider, 'Corte de pelo', 30, 1500) returning id into v_corte;
  insert into public.services (provider_id, name, duration_min, price_cents)
    values (v_provider, 'Corte + barba', 45, 2200) returning id into v_barba;
  insert into public.services (provider_id, name, duration_min, price_cents)
    values (v_provider, 'Tinte y peinado', 90, 4500) returning id into v_tinte;

  -- Huecos de lunes a sábado, desde mañana (hora de Madrid), los próximos 6 días laborables.
  v_day := (now() at time zone 'Europe/Madrid')::date;
  while v_days < 6 loop
    v_day := v_day + 1;
    continue when extract(isodow from v_day) = 7;
    v_days := v_days + 1;
    for i in 1 .. array_length(v_plan, 1) loop
      v_start := (v_day + v_plan[i]::time) at time zone 'Europe/Madrid';
      v_service := (array[v_corte, v_barba, v_tinte, v_corte, v_barba])[i];
      -- El trigger calcula ends_at y comprueba R2/R3.
      insert into public.slots (provider_id, service_id, starts_at, ends_at)
        values (v_provider, v_service, v_start, v_start);
    end loop;
  end loop;

  -- Dos citas futuras del cliente: el primer hueco de corte + barba y el primero de tinte.
  insert into public.bookings (slot_id, client_id)
  select id, v_client from (
    (select id from public.slots where provider_id = v_provider and service_id = v_barba order by starts_at limit 1)
    union all
    (select id from public.slots where provider_id = v_provider and service_id = v_tinte order by starts_at offset 1 limit 1)
  ) as s;

  -- Una cita pasada, para que "Mis citas" muestre historial. Los triggers impiden crear huecos
  -- en el pasado (R2): se desactiva solo el de escritura de huecos durante este insert.
  alter table public.slots disable trigger slots_before_write;
  v_day := (now() at time zone 'Europe/Madrid')::date - 3;
  if extract(isodow from v_day) = 7 then
    v_day := v_day - 1;
  end if;
  v_start := (v_day + time '11:00') at time zone 'Europe/Madrid';
  insert into public.slots (provider_id, service_id, starts_at, ends_at)
    values (v_provider, v_corte, v_start, v_start + interval '30 minutes')
    returning id into v_past_slot;
  alter table public.slots enable trigger slots_before_write;
  insert into public.bookings (slot_id, client_id) values (v_past_slot, v_client);
end;
$$;

-- Solo la ejecutan el propietario y pg_cron: nadie puede llamarla desde la API.
revoke all on function public.reset_demo_data() from public, anon, authenticated;

-- Programación diaria con pg_cron (04:00 UTC). Sin pg_cron, solo avisa.
do $$
begin
  begin
    create extension if not exists pg_cron;
  exception when others then
    raise notice 'pg_cron no está disponible (%): actívalo en Database → Extensions y vuelve a ejecutar este fichero.', sqlerrm;
    return;
  end;
  perform cron.unschedule(jobid) from cron.job where jobname = 'turnio-reset-demo';
  perform cron.schedule('turnio-reset-demo', '0 4 * * *', 'select public.reset_demo_data()');
  raise notice 'Demo programada: cada día a las 04:00 UTC.';
end;
$$;

select public.reset_demo_data();
