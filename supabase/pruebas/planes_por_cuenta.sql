-- Pruebas de 20261057_planes_por_cuenta.sql. Correr SOLO en el proyecto de PRUEBA, después de la migración.
-- Todo se deshace al final. Resultado: una fila con la cantidad de casos, si dieron todos bien y los que fallan.

begin;

create temp table resultados (n serial, caso text, ok boolean, detalle text) on commit drop;
create temp table ids (clave text primary key, valor text) on commit drop;
grant all on resultados, ids to authenticated, anon;
grant usage on sequence resultados_n_seq to authenticated, anon;

-- Preparación: una cuenta nueva (organizador) dueña de un complejo, con un cliente de la plataforma de
-- tipo organizador (plan de 1 empleado) vencido hace 30 días. El complejo NO tiene cliente propio.
insert into ids values ('hoy', (now() at time zone 'America/Argentina/Buenos_Aires')::date::text);
insert into ids values ('cuenta', gen_random_uuid()::text);
insert into auth.users (id, email, email_confirmed_at) select valor::uuid, 'cuenta-plan@prueba.test', now() from ids where clave = 'cuenta';
insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-4000-8000-0000000000f1', 'empleado-plan@prueba.test', now());
insert into organizers (id, username, name, role) select valor::uuid, 'cuenta-plan-prueba', 'Cuenta plan', 'organizador' from ids where clave = 'cuenta';
insert into complejos (id, dueno_id, reservas_habilitadas) select 'cprueba-cuenta', valor::uuid, true from ids where clave = 'cuenta';
insert into colaboradores (complejo_id, email, p_consumos) values ('cprueba-cuenta', 'empleado-plan@prueba.test', true);
with p as (insert into plataforma_planes (nombre, para, precio, modulo_cantina, empleados) values ('Plan cuenta prueba', 'organizador', 1000, true, 1) returning id)
insert into ids select 'plan', id::text from p;
with c as (
  insert into plataforma_clientes (tipo, ref_id, nombre, plan_id, modo, vence, dias_gracia)
  select 'organizador', (select valor from ids where clave = 'cuenta'), 'Cuenta plan', (select valor::uuid from ids where clave = 'plan'), 'bonificado', (select valor::date from ids where clave = 'hoy') - 30, 7
  returning id)
insert into ids select 'cliente', id::text from c;

insert into resultados (caso, ok) values ('Complejo bloqueado por el plan vencido de su cuenta', public.plan_bloqueado('complejo', 'cprueba-cuenta'));
insert into resultados (caso, ok) values ('Otro complejo sin relación: no bloqueado', not public.plan_bloqueado('complejo', 'cprueba-otro-que-no-existe'));

-- 1) El dueño: no puede vender (plan vencido) ni sumar un segundo empleado (tope 1)
select set_config('request.jwt.claims', json_build_object('sub', (select valor from ids where clave = 'cuenta'), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
begin
  insert into resultados (caso, ok) values ('mi_plan del dueño trae su plan',
    exists (select 1 from mi_plan() where tipo = 'organizador' and plan_nombre = 'Plan cuenta prueba' and estado = 'vencido'));
  begin
    insert into cuenta_consumos (complejo_id, cuenta_id, descripcion, cantidad, precio_unitario)
    select 'cprueba-cuenta', gen_random_uuid(), 'x', 1, 1;
    insert into resultados (caso, ok) values ('Con la cuenta vencida no se cargan consumos', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Con la cuenta vencida no se cargan consumos', sqlerrm = 'plan_vencido', sqlerrm); end;
end $$;

-- 2) El empleado ve el plan de la cuenta dueña
reset role;
select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-4000-8000-0000000000f1', 'email', 'empleado-plan@prueba.test', 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
begin
  insert into resultados (caso, ok, detalle) values ('mi_plan del empleado trae el plan de la cuenta dueña',
    exists (select 1 from mi_plan() where tipo = 'organizador' and plan_nombre = 'Plan cuenta prueba'),
    (select string_agg(tipo || ':' || coalesce(plan_nombre, '-'), ', ') from mi_plan()));
end $$;

-- 3) Al día: se desbloquea; el tope de empleados sale del plan de la cuenta
reset role;
update plataforma_clientes set vence = null where id = (select valor::uuid from ids where clave = 'cliente');
insert into resultados (caso, ok) values ('Cuenta al día: el complejo no está bloqueado', not public.plan_bloqueado('complejo', 'cprueba-cuenta'));
select set_config('request.jwt.claims', json_build_object('sub', (select valor from ids where clave = 'cuenta'), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
begin
  begin
    insert into colaboradores (complejo_id, email) values ('cprueba-cuenta', 'segundo-plan@prueba.test');
    insert into resultados (caso, ok) values ('Tope de empleados del plan de la cuenta', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Tope de empleados del plan de la cuenta', sqlerrm = 'tope_empleados', sqlerrm); end;
end $$;

reset role;
select count(*) as casos, bool_and(ok) as todo_ok, string_agg(case when not ok then caso || ' (' || coalesce(detalle, '') || ')' end, ' | ') as fallan, 'FIN_PLANES_CUENTA' as fin from resultados;
rollback;
