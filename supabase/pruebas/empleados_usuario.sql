-- Pruebas de 20261062_empleados_usuario.sql. Correr SOLO en el proyecto de PRUEBA, después de la
-- migración. Todo se deshace al final (también la función "cuentas", que se apaga durante la prueba).
-- Resultado: una fila con la cantidad de casos, si dieron todos bien y los que fallan.

begin;

create temp table resultados (n serial, caso text, ok boolean, detalle text) on commit drop;
create temp table ids (clave text primary key, valor text) on commit drop;
grant all on resultados, ids to authenticated, anon;
grant usage on sequence resultados_n_seq to authenticated, anon;

-- Preparación (administrador): K = empleado con usuario, T = empleado por teléfono, X = otra cuenta
insert into ids values ('org', (select id::text from organizers where username = 'organizador-prueba')),
  ('k', gen_random_uuid()::text), ('t', gen_random_uuid()::text), ('x', gen_random_uuid()::text);
insert into auth.users (id, aud, role, email, email_confirmed_at, created_at, updated_at)
select valor::uuid, 'authenticated', 'authenticated', 'pcaja@empleado.klubik.invalid', now(), now(), now() from ids where clave = 'k';
insert into auth.users (id, aud, role, phone, phone_confirmed_at, created_at, updated_at)
select valor::uuid, 'authenticated', 'authenticated', '5493446999501', now(), now(), now() from ids where clave = 't';
insert into auth.users (id, aud, role, email, email_confirmed_at, created_at, updated_at)
select valor::uuid, 'authenticated', 'authenticated', 'otra@prueba.test', now(), now(), now() from ids where clave = 'x';
insert into complejos (id, dueno_id, reservas_habilitadas) values ('cprueba-usr', (select valor::uuid from ids where clave = 'org'), true);
update funciones set activa = true where clave = 'cuentas';
insert into colaboradores (complejo_id, telefono, nombre, p_agenda) values ('cprueba-usr', '5493446999501', 'Por teléfono', true);
update funciones set activa = false where clave = 'cuentas';

-- Reglas de la tabla, como la Edge Function (sin usuario logueado) y con Cuentas apagada
do $$
declare v_k uuid := (select valor::uuid from ids where clave = 'k');
begin
  begin
    insert into colaboradores (complejo_id, telefono) values ('cprueba-usr', '5493446999502');
    insert into resultados (caso, ok) values ('Cuentas apagada: no se carga un empleado por teléfono', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Cuentas apagada: no se carga un empleado por teléfono', sqlerrm = 'funcion_apagada', sqlerrm); end;
  begin
    insert into colaboradores (complejo_id, nombre, usuario, auth_id, p_consumos) values ('cprueba-usr', 'Caja', 'pcaja', v_k, true);
    insert into resultados (caso, ok) values ('Cuentas apagada: la función sí carga un empleado con usuario', true);
  exception when others then insert into resultados (caso, ok, detalle) values ('Cuentas apagada: la función sí carga un empleado con usuario', false, sqlerrm); end;
  begin
    insert into colaboradores (complejo_id, usuario) values ('cprueba-usr', 'psolo');
    insert into resultados (caso, ok) values ('Usuario sin cuenta: lo rechaza', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Usuario sin cuenta: lo rechaza', true, sqlerrm); end;
  begin
    insert into colaboradores (complejo_id, usuario, auth_id) values ('cprueba-usr', 'P Caja', (select valor::uuid from ids where clave = 'x'));
    insert into resultados (caso, ok) values ('Usuario con mayúsculas o espacios: lo rechaza', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Usuario con mayúsculas o espacios: lo rechaza', true, sqlerrm); end;
  begin
    insert into colaboradores (complejo_id, usuario, auth_id) values ('cprueba-usr', 'pcaja', (select valor::uuid from ids where clave = 'x'));
    insert into resultados (caso, ok) values ('Mismo usuario dos veces: lo rechaza', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Mismo usuario dos veces: lo rechaza', sqlstate = '23505', sqlerrm); end;
end $$;

-- 1) El dueño, desde la app: no puede poner ni cambiar usuario/cuenta; sí los permisos
select set_config('request.jwt.claims', json_build_object('sub', (select valor from ids where clave = 'org'), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
begin
  begin
    insert into colaboradores (complejo_id, usuario, auth_id) values ('cprueba-usr', 'potro', (select valor::uuid from ids where clave = 'x'));
    insert into resultados (caso, ok) values ('Dueño: no crea empleados con usuario por su cuenta', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Dueño: no crea empleados con usuario por su cuenta', sqlerrm = 'usuario_solo_por_funcion', sqlerrm); end;
  begin
    update colaboradores set auth_id = (select valor::uuid from ids where clave = 'x') where usuario = 'pcaja';
    insert into resultados (caso, ok) values ('Dueño: no cambia la cuenta de un empleado', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Dueño: no cambia la cuenta de un empleado', sqlerrm = 'usuario_solo_por_funcion', sqlerrm); end;
  update colaboradores set p_agenda = true where usuario = 'pcaja';
  insert into resultados (caso, ok) values ('Dueño: ve a su empleado con usuario y le cambia los permisos',
    (select p_agenda from colaboradores where usuario = 'pcaja'));
end $$;

-- 2) El empleado con usuario, con Cuentas apagada
reset role;
select set_config('request.jwt.claims', json_build_object('sub', (select valor from ids where clave = 'k'), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
begin
  insert into resultados (caso, ok) values ('Con usuario: ve el complejo aunque Cuentas esté apagada', exists (select 1 from mis_complejos_colaborador() where complejo_id = 'cprueba-usr' and p_consumos));
  insert into resultados (caso, ok) values ('Con usuario: tiene permiso de cantina', colaborador_permiso('cprueba-usr', 'consumos'));
  insert into resultados (caso, ok) values ('Con usuario: tiene el permiso de agenda que le dio el dueño', colaborador_permiso('cprueba-usr', 'agenda'));
  insert into resultados (caso, ok) values ('Con usuario: no tiene permisos que no le dieron', not colaborador_permiso('cprueba-usr', 'torneos'));
  begin
    perform cerrar_sesiones_empleado(auth.uid());
    insert into resultados (caso, ok) values ('Desde la app nadie puede cerrar sesiones de empleados', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Desde la app nadie puede cerrar sesiones de empleados', sqlstate = '42501', sqlerrm); end;
end $$;

-- 3) El empleado por teléfono: con Cuentas apagada no entra; prendida, sí (como antes)
reset role;
select set_config('request.jwt.claims', json_build_object('sub', (select valor from ids where clave = 't'), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
begin
  insert into resultados (caso, ok) values ('Por teléfono con Cuentas apagada: no ve el complejo', not exists (select 1 from mis_complejos_colaborador() where complejo_id = 'cprueba-usr'));
end $$;
reset role;
update funciones set activa = true where clave = 'cuentas';
set local role authenticated;
do $$
begin
  insert into resultados (caso, ok) values ('Por teléfono con Cuentas prendida: ve el complejo', exists (select 1 from mis_complejos_colaborador() where complejo_id = 'cprueba-usr'));
end $$;

-- 4) Otra cuenta cualquiera no es empleada
reset role;
select set_config('request.jwt.claims', json_build_object('sub', (select valor from ids where clave = 'x'), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
begin
  insert into resultados (caso, ok) values ('Otra cuenta: no ve el complejo ni tiene permisos', not exists (select 1 from mis_complejos_colaborador()) and not colaborador_permiso('cprueba-usr', 'consumos'));
end $$;

-- 5) Avisos, cierre de sesiones y baja (administrador)
reset role;
update funciones set activa = false where clave = 'cuentas';
do $$
declare v_k uuid := (select valor::uuid from ids where clave = 'k');
begin
  insert into resultados (caso, ok) values ('Avisos de agenda: le llegan al empleado con usuario', v_k in (select * from _empleados_con('cprueba-usr', 'agenda')));
  begin
    perform cerrar_sesiones_empleado((select valor::uuid from ids where clave = 'x'));
    insert into resultados (caso, ok) values ('Cerrar sesiones: solo de empleados', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Cerrar sesiones: solo de empleados', sqlerrm = 'no_es_empleado', sqlerrm); end;
  begin
    perform cerrar_sesiones_empleado(v_k);
    insert into resultados (caso, ok) values ('Cerrar sesiones de un empleado: anda', true);
  exception when others then insert into resultados (caso, ok, detalle) values ('Cerrar sesiones de un empleado: anda', false, sqlerrm); end;
  delete from auth.users where id = v_k;
  insert into resultados (caso, ok) values ('Baja: al borrar la cuenta se va de la lista', not exists (select 1 from colaboradores where usuario = 'pcaja'));
end $$;

select count(*) as casos, bool_and(ok) as todo_ok, string_agg(case when not ok then caso || ' (' || coalesce(detalle, '') || ')' end, ' | ') as fallan, 'FIN_PRUEBA_EMPLEADOS' as fin from resultados;
rollback;
