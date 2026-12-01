-- Pruebas de 20261056_extracto_y_tope.sql. Correr SOLO en el proyecto de PRUEBA, después de la migración
-- (con la función "cantina" prendida). Todo se deshace al final. Resultado: una fila con la cantidad de
-- casos, si dieron todos bien y los que fallan.

begin;

create temp table resultados (n serial, caso text, ok boolean, detalle text) on commit drop;
create temp table ids (clave text primary key, valor text) on commit drop;
grant all on resultados, ids to authenticated;
grant usage on sequence resultados_n_seq to authenticated;

-- Preparación (administrador)
insert into ids values ('org', (select id::text from organizers where username = 'organizador-prueba'));
insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-4000-8000-0000000000e1', 'tope-buffet@prueba.test', now());
insert into complejos (id, dueno_id, reservas_habilitadas) values ('cprueba-tope', (select valor::uuid from ids where clave = 'org'), true);
insert into colaboradores (complejo_id, email, p_agenda, p_consumos) values ('cprueba-tope', 'tope-buffet@prueba.test', false, true);
with c as (insert into cuentas (complejo_id, nombre) values ('cprueba-tope', 'Ivo Prueba') returning id)
insert into ids select 'cuenta', id::text from c;
insert into torneos (id, organizador_id, datos)
select 'tprueba-tope', valor::uuid, jsonb_build_object('id', 'tprueba-tope', 'name', 'Torneo tope', 'precioJugador', 10000,
  'categories', jsonb_build_array(jsonb_build_object('id', 'c1', 'name', '7ma', 'pairs', jsonb_build_array(jsonb_build_object('id', 'p1', 'name', 'Prueba Ivo / Prueba Otro')))))
from ids where clave = 'org';
insert into cuenta_jugadores (torneo_id, categoria_id, pareja_id, jugador, cuenta_id, complejo_id)
select 'tprueba-tope', 'c1', 'p1', 1, valor::uuid, 'cprueba-tope' from ids where clave = 'cuenta';

-- 1) El dueño
select set_config('request.jwt.claims', json_build_object('sub', (select valor from ids where clave = 'org'), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare
  v_cuenta uuid := (select valor::uuid from ids where clave = 'cuenta');
  j jsonb;
  n int;
begin
  perform poner_tope_fiado('cprueba-tope', 50000);
  insert into resultados (caso, ok) values ('El dueño pone el tope general', (select tope_fiado = 50000 from complejos where id = 'cprueba-tope'));

  begin
    perform poner_tope_fiado('cprueba-tope', -5);
    insert into resultados (caso, ok) values ('Tope general negativo: rechazado', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Tope general negativo: rechazado', sqlerrm = 'datos_invalidos', sqlerrm); end;

  update cuentas set tope = 20000 where id = v_cuenta;
  insert into resultados (caso, ok) values ('El dueño pone el tope de una cuenta', (select tope = 20000 from cuentas where id = v_cuenta));
  insert into resultados (caso, ok) values ('cuentas_con_saldo trae el tope', (select tope = 20000 from cuentas_con_saldo('cprueba-tope') where id = v_cuenta));

  -- Movimientos: una venta a cuenta, un consumo suelto, un pago y un pago de inscripción
  j := vender('cprueba-tope', jsonb_build_array(jsonb_build_object('descripcion', 'Gatorade', 'precio', 2500, 'cantidad', 2)), '[]'::jsonb, 0, v_cuenta);
  insert into cuenta_consumos (complejo_id, cuenta_id, descripcion, cantidad, precio_unitario) values ('cprueba-tope', v_cuenta, 'Alfajor', 1, 1500);
  insert into cuenta_pagos (complejo_id, cuenta_id, monto, medio) values ('cprueba-tope', v_cuenta, 3000, 'efectivo');
  insert into pagos_inscripcion (torneo_id, organizador_id, categoria_id, pareja_id, jugador, monto, medio)
  select 'tprueba-tope', valor::uuid, 'c1', 'p1', 1, 4000, 'transferencia' from ids where clave = 'org';

  select count(*) into n from extracto_cuenta(v_cuenta);
  insert into resultados (caso, ok, detalle) values ('El extracto trae los 5 movimientos', n = 5, n::text);
  insert into resultados (caso, ok, detalle) values ('La venta trae su número',
    (select venta_numero is not null and venta_id is not null and debe = 5000 from extracto_cuenta(v_cuenta) where tipo = 'consumo' and descripcion like 'Venta%'),
    (select string_agg(tipo || ':' || coalesce(descripcion, '') || ':' || debe, ', ') from extracto_cuenta(v_cuenta)));
  insert into resultados (caso, ok) values ('El consumo suelto no tiene venta',
    (select venta_id is null and debe = 1500 from extracto_cuenta(v_cuenta) where descripcion = 'Alfajor'));
  insert into resultados (caso, ok) values ('La inscripción entra con su precio',
    (select debe = 10000 and haber = 0 from extracto_cuenta(v_cuenta) where tipo = 'inscripcion'));
  insert into resultados (caso, ok) values ('El pago de inscripción entra en el haber',
    (select haber = 4000 and medio = 'transferencia' from extracto_cuenta(v_cuenta) where tipo = 'pago_inscripcion'));
  insert into resultados (caso, ok, detalle) values ('Debe − haber = lo que debe (consumos + inscripción)',
    (select sum(debe) - sum(haber) from extracto_cuenta(v_cuenta)) = 3500 + 6000,
    (select (sum(debe) - sum(haber))::text from extracto_cuenta(v_cuenta)));
  insert into resultados (caso, ok) values ('La inscripción va antes que su pago',
    (select fecha from extracto_cuenta(v_cuenta) where tipo = 'inscripcion') <= (select fecha from extracto_cuenta(v_cuenta) where tipo = 'pago_inscripcion'));

  -- Venta anulada: el renglón ya no lleva número de venta
  perform anular_venta((j->>'venta_id')::uuid);
  insert into resultados (caso, ok, detalle) values ('Venta anulada: sale del extracto',
    (select count(*) from extracto_cuenta(v_cuenta)) = 4, (select count(*)::text from extracto_cuenta(v_cuenta)));
exception when others then insert into resultados (caso, ok, detalle) values ('Bloque del dueño sin errores', false, sqlerrm);
end $$;

-- 2) El empleado con permiso de cantina
reset role;
select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-4000-8000-0000000000e1', 'email', 'tope-buffet@prueba.test', 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare
  v_cuenta uuid := (select valor::uuid from ids where clave = 'cuenta');
begin
  insert into resultados (caso, ok) values ('El empleado ve el extracto', (select count(*) > 0 from extracto_cuenta(v_cuenta)));
  update cuentas set nota = 'paga los viernes' where id = v_cuenta;
  insert into resultados (caso, ok) values ('El empleado corrige la nota', (select nota = 'paga los viernes' from cuentas where id = v_cuenta));
  begin
    update cuentas set tope = 999999 where id = v_cuenta;
    insert into resultados (caso, ok) values ('El empleado no cambia el tope', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('El empleado no cambia el tope', sqlerrm = 'solo_dueno', sqlerrm); end;
  begin
    insert into cuentas (complejo_id, nombre, tope) values ('cprueba-tope', 'Con tope', 100);
    insert into resultados (caso, ok) values ('El empleado no crea cuentas con tope', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('El empleado no crea cuentas con tope', sqlerrm = 'solo_dueno', sqlerrm); end;
  begin
    perform poner_tope_fiado('cprueba-tope', 1);
    insert into resultados (caso, ok) values ('El empleado no cambia el tope general', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('El empleado no cambia el tope general', sqlerrm = 'no_autorizado', sqlerrm); end;
end $$;

-- 3) Alguien de afuera
reset role;
select set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
begin
  begin
    perform * from extracto_cuenta((select valor::uuid from ids where clave = 'cuenta'));
    insert into resultados (caso, ok) values ('Un extraño no ve el extracto', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Un extraño no ve el extracto', sqlerrm = 'no_autorizado', sqlerrm); end;
end $$;

reset role;
select count(*) as casos, bool_and(ok) as todo_ok, string_agg(case when not ok then caso || ' (' || coalesce(detalle, '') || ')' end, ' | ') as fallan, 'FIN_TOPE' as fin from resultados;
rollback;
