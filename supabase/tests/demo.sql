-- Después de ejecutar demo.sql (dos veces): datos completos, futuros y sin restos.
\set ON_ERROR_STOP on
\o /dev/null
\echo demo: nombres restaurados y sin servicios ajenos a la demo
select tests.rows($$select 1 from public.profiles where full_name in ('Laura Peluquería', 'Carlos Ruiz')$$, 2);
select tests.rows($$select 1 from public.services s join auth.users u on u.id = s.provider_id
  where u.email = 'profesional@turnio-demo.com'$$, 3);
select tests.rows($$select 1 from public.services where name = 'Servicio prueba revisor'$$, 0);

\echo demo: 30 huecos futuros en 6 días (sin domingos) y una cita pasada
select tests.rows($$select 1 from public.slots s join auth.users u on u.id = s.provider_id
  where u.email = 'profesional@turnio-demo.com' and s.starts_at > now()$$, 30);
select tests.rows($$select 1 from public.slots s join auth.users u on u.id = s.provider_id
  where u.email = 'profesional@turnio-demo.com'
    and extract(isodow from s.starts_at at time zone 'Europe/Madrid') = 7$$, 0);
select tests.rows($$select 1 from public.bookings b join public.slots s on s.id = b.slot_id
  join auth.users u on u.id = b.client_id
  where u.email = 'cliente@turnio-demo.com' and b.status = 'confirmed' and s.starts_at > now()$$, 2);
select tests.rows($$select 1 from public.bookings b join public.slots s on s.id = b.slot_id
  join auth.users u on u.id = b.client_id
  where u.email = 'cliente@turnio-demo.com' and s.starts_at < now()$$, 1);

\echo demo: la página pública muestra 28 huecos libres y el trigger de huecos sigue activo
select tests.rows($$select 1 from public.free_slots((select id from auth.users where email = 'profesional@turnio-demo.com'))$$, 28);
select tests.rows($$select 1 from pg_trigger where tgname = 'slots_before_write' and tgenabled = 'O'$$, 1);

\echo demo: nadie puede ejecutar reset_demo_data desde la API
reset role;
set role anon;
select tests.fails($$select public.reset_demo_data()$$, '42501');
reset role;
set role authenticated;
select tests.fails($$select public.reset_demo_data()$$, '42501');
reset role;

\echo
\echo los tests de la demo pasan
