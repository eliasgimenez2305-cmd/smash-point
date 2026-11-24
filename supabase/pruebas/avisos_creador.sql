-- Pruebas de 20261058_avisos_creador.sql. Correr SOLO en el proyecto de PRUEBA, después de la migración.
-- Todo se deshace al final. Resultado: una fila con la cantidad de casos, si dieron todos bien y los que fallan.

begin;

create temp table resultados (n serial, caso text, ok boolean, detalle text) on commit drop;
create temp table ids (clave text primary key, valor text) on commit drop;
grant all on resultados, ids to authenticated, anon;
grant usage on sequence resultados_n_seq to authenticated, anon;

insert into ids values ('creador', (select id::text from organizers where role = 'creador' order by created_at limit 1));
insert into ids values ('hoy', (now() at time zone 'America/Argentina/Buenos_Aires')::date::text);
insert into ids values ('cuenta', gen_random_uuid()::text);
insert into auth.users (id, email, email_confirmed_at) select valor::uuid, 'sin-plan@prueba.test', now() from ids where clave = 'cuenta';
insert into organizers (id, username, name, role) select valor::uuid, 'sin-plan-prueba', 'Padel Norte Prueba', 'organizador' from ids where clave = 'cuenta';

create or replace function pg_temp.avisos(p_tipo text, p_ref text default null) returns int language sql as $$
  select count(*)::int from notificaciones where usuario_id = (select valor::uuid from ids where clave = 'creador')
    and tipo = p_tipo and (p_ref is null or ref = p_ref);
$$;

-- 1) Torneo de una cuenta sin plan: torneo nuevo + cuenta sin plan
insert into torneos (id, organizador_id, datos)
select 'tprueba-avc1', valor::uuid, jsonb_build_object('id', 'tprueba-avc1', 'name', 'Súper 8 Navidad', 'date', '2026-12-20') from ids where clave = 'cuenta';
insert into resultados (caso, ok, detalle) values ('Torneo nuevo: aviso al creador', pg_temp.avisos('torneo_nuevo', 'tprueba-avc1') = 1,
  (select texto from notificaciones where tipo = 'torneo_nuevo' and ref = 'tprueba-avc1' limit 1));
insert into resultados (caso, ok) values ('El aviso dice la fecha y que no está en Clientes',
  (select texto like '%Súper 8 Navidad (20/12)%No está en Clientes%' from notificaciones where tipo = 'torneo_nuevo' and ref = 'tprueba-avc1' limit 1));
insert into resultados (caso, ok) values ('Cuenta sin plan: aviso una vez', pg_temp.avisos('cuenta_sin_plan', (select valor from ids where clave = 'cuenta')) = 1);
insert into torneos (id, organizador_id, datos)
select 'tprueba-avc2', valor::uuid, jsonb_build_object('id', 'tprueba-avc2', 'name', 'Otro') from ids where clave = 'cuenta';
insert into resultados (caso, ok) values ('Segundo torneo: no repite cuenta sin plan', pg_temp.avisos('cuenta_sin_plan', (select valor from ids where clave = 'cuenta')) = 1);

-- 2) Torneo "solo información": sin aviso
insert into torneos (id, organizador_id, datos)
select 'tprueba-avc3', valor::uuid, jsonb_build_object('id', 'tprueba-avc3', 'name', 'Info', 'infoOnly', true) from ids where clave = 'cuenta';
insert into resultados (caso, ok) values ('Torneo solo información: sin aviso', pg_temp.avisos('torneo_nuevo', 'tprueba-avc3') = 0);

-- 3) El creador apaga "torneo nuevo"
insert into avisos_apagados (usuario_id, tipo) select valor::uuid, 'torneo_nuevo' from ids where clave = 'creador';
insert into torneos (id, organizador_id, datos)
select 'tprueba-avc4', valor::uuid, jsonb_build_object('id', 'tprueba-avc4', 'name', 'Apagado') from ids where clave = 'cuenta';
insert into resultados (caso, ok) values ('Aviso apagado: no llega', pg_temp.avisos('torneo_nuevo', 'tprueba-avc4') = 0);

-- 4) Revisión diaria: por vencer en 3 días, en gracia (venció ayer) y vencido (terminó la gracia)
with c as (insert into plataforma_clientes (tipo, nombre, modo, vence, dias_gracia, cuota_mensual)
  select 'otro', 'Cliente vence 3', 'bonificado', (select valor::date from ids where clave = 'hoy') + 3, 7, 50000 returning id)
insert into ids select 'c3', id::text from c;
with c as (insert into plataforma_clientes (tipo, nombre, modo, vence, dias_gracia)
  select 'otro', 'Cliente gracia', 'bonificado', (select valor::date from ids where clave = 'hoy') - 1, 7 returning id)
insert into ids select 'cg', id::text from c;
with c as (insert into plataforma_clientes (tipo, nombre, modo, vence, dias_gracia)
  select 'otro', 'Cliente vencido', 'bonificado', (select valor::date from ids where clave = 'hoy') - 8, 7 returning id)
insert into ids select 'cv', id::text from c;
select public.avisar_creador_diario();
insert into resultados (caso, ok, detalle) values ('Plan por vencer en 3 días',
  exists (select 1 from notificaciones where tipo = 'plan_por_vencer' and ref like (select valor from ids where clave = 'c3') || '%' and texto like '%vence en 3 días%'),
  (select string_agg(tipo || ': ' || texto, ' | ') from notificaciones where tipo like 'plan_%' and usuario_id = (select valor::uuid from ids where clave = 'creador')));
insert into resultados (caso, ok) values ('En gracia el día después de vencer',
  exists (select 1 from notificaciones where tipo = 'plan_en_gracia' and ref like (select valor from ids where clave = 'cg') || '%'));
insert into resultados (caso, ok) values ('Vencido al terminar la gracia',
  exists (select 1 from notificaciones where tipo = 'plan_vencido' and ref like (select valor from ids where clave = 'cv') || '%'));
select public.avisar_creador_diario();
insert into resultados (caso, ok) values ('Correr dos veces no repite avisos',
  (select count(*) from notificaciones where tipo = 'plan_por_vencer' and ref like (select valor from ids where clave = 'c3') || '%') = 1);

-- 5) Preferencias: el creador solo ve y cambia las suyas
select set_config('request.jwt.claims', json_build_object('sub', (select valor from ids where clave = 'creador'), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
begin
  insert into resultados (caso, ok) values ('El creador ve sus avisos apagados', (select count(*) from avisos_apagados) = 1);
  begin
    insert into avisos_apagados (usuario_id, tipo) values (gen_random_uuid(), 'torneo_nuevo');
    insert into resultados (caso, ok) values ('No puede apagar avisos de otro', false);
  exception when others then insert into resultados (caso, ok) values ('No puede apagar avisos de otro', true); end;
end $$;

reset role;
select count(*) as casos, bool_and(ok) as todo_ok, string_agg(case when not ok then caso || ' (' || coalesce(detalle, '') || ')' end, ' | ') as fallan, 'FIN_AVISOS_CREADOR' as fin from resultados;
rollback;
