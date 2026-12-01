-- Pruebas de 20261061_parte_a_cuenta.sql. Correr SOLO en el proyecto de PRUEBA, después de 20261060 y
-- 20261061 (con las funciones prendidas). Todo se deshace al final.
--
-- Turno de $30.000 entre 4 (Gatorade del 1, agua del 1 y el 2): el 3 y el 2 pasan su parte a la
-- cuenta de Pedro, el 1 y el 4 pagan. Después se anula lo de la cuenta.

begin;

create temp table resultados (n serial, caso text, ok boolean, detalle text) on commit drop;
create temp table ids (clave text primary key, valor text) on commit drop;
grant all on resultados, ids to authenticated, anon;
grant usage on sequence resultados_n_seq to authenticated, anon;

insert into ids values ('org', (select id::text from organizers where username = 'organizador-prueba'));
insert into complejos (id, dueno_id, reservas_habilitadas) values ('cprueba-acuenta', (select valor::uuid from ids where clave = 'org'), true);
with c as (insert into canchas (complejo_id, nombre, apertura, cierre) values ('cprueba-acuenta', 'Cancha 1', '00:00', '23:30') returning id)
insert into ids select 'cancha', id::text from c;
with c as (insert into cuentas (complejo_id, nombre) values ('cprueba-acuenta', 'Pedro') returning id)
insert into ids select 'cuenta', id::text from c;

create or replace function pg_temp.descuadre() returns bigint language sql as $$
  select coalesce(sum(caja_hoy - libro), 0) from control_libro_caja() where dueno_id = (select valor::uuid from ids where clave = 'org') and mes = to_char(_fecha_ar(now()), 'YYYY-MM');
$$;
create or replace function pg_temp.deben(p_reserva uuid) returns text language sql as $$
  select string_agg(((j->>'debe')::numeric)::int::text, ',' order by (j->>'n')::int) from jsonb_array_elements(turno_dividido(p_reserva)->'jugadores') j;
$$;
create or replace function pg_temp.debe_cuenta() returns numeric language sql as $$
  select coalesce(sum(cantidad * precio_unitario), 0) from cuenta_consumos where cuenta_id = (select valor::uuid from ids where clave = 'cuenta');
$$;
insert into ids values ('descuadre', pg_temp.descuadre()::text);

select set_config('request.jwt.claims', json_build_object('sub', (select valor from ids where clave = 'org'), 'role', 'authenticated')::text, true);
do $$
declare
  v_org uuid := (select valor::uuid from ids where clave = 'org');
  v_cancha uuid := (select valor::uuid from ids where clave = 'cancha');
  v_cuenta uuid := (select valor::uuid from ids where clave = 'cuenta');
  d date := _fecha_ar(now());
  t uuid; v uuid; agua uuid; gato uuid; pasado numeric; otra uuid;
  turno_nuevo text := 'insert into reservas (complejo_id, cancha_id, fecha, inicio, fin, nombre, precio) values ($1, $2, $3, ($3 + make_time($4, 0, 0)) at time zone ''America/Argentina/Buenos_Aires'', ($3 + make_time($4, 30, 0)) at time zone ''America/Argentina/Buenos_Aires'', $5, $6) returning id';
begin
  perform abrir_caja_conteo('cprueba-acuenta', '{}');
  execute turno_nuevo into t using 'cprueba-acuenta', v_cancha, d, 21, 'Partido', 30000;
  insert into ventas (complejo_id, subtotal, total, vendido_por, reserva_id, pendiente, created_at)
    values ('cprueba-acuenta', 4000, 4000, v_org, t, 4000, now() - interval '1 hour') returning id into v;
  insert into venta_items (venta_id, complejo_id, descripcion, cantidad, precio_unitario) values (v, 'cprueba-acuenta', 'Agua', 1, 1500) returning id into agua;
  insert into venta_items (venta_id, complejo_id, descripcion, cantidad, precio_unitario) values (v, 'cprueba-acuenta', 'Gatorade', 1, 2500) returning id into gato;
  perform dividir_turno(t, 4);
  perform asignar_item_turno(gato, array[1]);
  perform asignar_item_turno(agua, array[1, 2]);

  -- 1) El 3 pasa su parte (solo cancha) a la cuenta de Pedro
  pasado := pasar_parte_a_cuenta(t, 3, v_cuenta);
  insert into resultados (caso, ok, detalle) values ('El 3 pasa $7.500 a la cuenta: ya no debe en el turno y la cuenta debe $7.500',
    pasado = 7500 and pg_temp.deben(t) = '10750,8250,0,7500' and pg_temp.debe_cuenta() = 7500, pg_temp.deben(t) || ' / cuenta ' || pg_temp.debe_cuenta());
  insert into resultados (caso, ok, detalle) values ('El consumo de la cuenta dice de qué turno es',
    (select descripcion from cuenta_consumos where cuenta_id = v_cuenta) = 'Turno ' || to_char(d, 'DD/MM') || ' 21:00 · su parte',
    (select descripcion from cuenta_consumos where cuenta_id = v_cuenta));
  insert into resultados (caso, ok, detalle) values ('El jugador 3 queda con la cuenta y el nombre de Pedro, y "A cuenta" como medio',
    (select cuenta_id = v_cuenta and nombre = 'Pedro' from turno_partes where reserva_id = t and n = 3)
    and (select j->'medios' = '["cuenta"]'::jsonb and (j->>'a_cuenta')::numeric = 7500 from jsonb_array_elements(turno_dividido(t)->'jugadores') j where (j->>'n')::int = 3),
    (turno_dividido(t)->'jugadores'->2)::text);
  insert into resultados (caso, ok) values ('Pasar a cuenta no va al libro de caja', pg_temp.descuadre() = (select valor::bigint from ids where clave = 'descuadre'));
  begin
    perform pasar_parte_a_cuenta(t, 3, v_cuenta);
    insert into resultados (caso, ok) values ('No se pasa dos veces', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('No se pasa dos veces', sqlerrm = 'nada_para_cobrar', sqlerrm); end;

  -- 2) El 2 pasa su parte (cancha + media agua): la venta baja lo pendiente
  pasado := pasar_parte_a_cuenta(t, 2, v_cuenta);
  insert into resultados (caso, ok, detalle) values ('El 2 pasa $8.250 (con $750 del agua): la venta queda debiendo solo lo del 1',
    pasado = 8250 and pg_temp.deben(t) = '10750,0,0,7500' and pg_temp.debe_cuenta() = 15750 and (select pendiente from ventas where id = v) = 3250,
    pg_temp.deben(t) || ' / pendiente ' || (select pendiente from ventas where id = v));

  -- 3) Pagan el 1 y el 4: el turno queda cobrado
  perform cobrar_parte_turno(t, 1, '[{"medio": "mercado_pago", "monto": 10750}]');
  perform cobrar_parte_turno(t, 4, '[{"medio": "efectivo", "monto": 7500}]');
  insert into resultados (caso, ok, detalle) values ('Pagaron 2 y 2 pasaron a cuenta: el turno queda "dividido" y la venta sin pendiente',
    (select medio_pago = 'dividido' from reservas where id = t) and pg_temp.deben(t) = '0,0,0,0' and (select pendiente from ventas where id = v) = 0,
    pg_temp.deben(t));
  insert into resultados (caso, ok, detalle) values ('El libro sigue cuadrando (solo entra lo que se pagó en plata)',
    pg_temp.descuadre() = (select valor::bigint from ids where clave = 'descuadre'), pg_temp.descuadre()::text);

  -- 4) El dueño anula el consumo del 3 en la cuenta: vuelve a deberse en el turno
  delete from cuenta_consumos where id = (select consumo_id from turno_a_cuenta where reserva_id = t and parte = 3 limit 1);
  insert into resultados (caso, ok, detalle) values ('Anular el consumo en la cuenta: el 3 vuelve a deber $7.500 y el turno queda sin cobrar',
    pg_temp.deben(t) = '0,0,7500,0' and (select medio_pago is null from reservas where id = t) and pg_temp.debe_cuenta() = 8250,
    pg_temp.deben(t) || ' / cuenta ' || pg_temp.debe_cuenta());

  -- 5) "Anular pago" del 2 también deshace lo pasado a cuenta (y la venta vuelve a deber lo suyo)
  perform anular_pagos_parte(t, 2);
  insert into resultados (caso, ok, detalle) values ('Anular lo del 2: sale de la cuenta y vuelve a deber $8.250 (con su agua)',
    pg_temp.deben(t) = '0,8250,7500,0' and pg_temp.debe_cuenta() = 0 and (select pendiente from ventas where id = v) = 750
    and not exists (select 1 from turno_a_cuenta where reserva_id = t),
    pg_temp.deben(t) || ' / cuenta ' || pg_temp.debe_cuenta());

  -- 6) Con lo pasado a cuenta no se cambia la división; una cuenta de otro complejo no sirve
  perform pasar_parte_a_cuenta(t, 3, v_cuenta);
  begin
    perform dividir_turno(t, 3);
    insert into resultados (caso, ok) values ('Con algo pasado a cuenta no se cambia la cantidad de jugadores', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Con algo pasado a cuenta no se cambia la cantidad de jugadores', sqlerrm = 'division_con_pagos', sqlerrm); end;
  insert into complejos (id, dueno_id, reservas_habilitadas) values ('cprueba-acuenta2', v_org, true);
  insert into cuentas (complejo_id, nombre) values ('cprueba-acuenta2', 'Otro') returning id into otra;
  begin
    perform pasar_parte_a_cuenta(t, 2, otra);
    insert into resultados (caso, ok) values ('Una cuenta de otro complejo no sirve', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Una cuenta de otro complejo no sirve', sqlerrm = 'cuenta_invalida', sqlerrm); end;
end $$;

reset role;
select count(*) as casos, bool_and(ok) as todo_ok, string_agg(case when not ok then caso || ' (' || coalesce(detalle, '') || ')' end, ' | ') as fallan from resultados;
rollback;
