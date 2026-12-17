-- Los dos usuarios de prueba de la demo, con un perfil "vandalizado" que demo.sql debe restaurar.
insert into auth.users (email, raw_user_meta_data) values
  ('profesional@turnio-demo.com', '{"full_name": "Laura", "role": "provider"}'),
  ('cliente@turnio-demo.com', '{"full_name": "Carlos"}');
update public.profiles set full_name = 'texto feo'
where id = (select id from auth.users where email = 'profesional@turnio-demo.com');
insert into public.services (provider_id, name, duration_min, price_cents)
select id, 'Servicio prueba revisor', 30, 1250 from auth.users where email = 'profesional@turnio-demo.com';
