-- Pruebas de 20261060_turno_dividido.sql. Correr SOLO en el proyecto de PRUEBA, después de la migración
-- (con las funciones prendidas). Todo se deshace al final.
--
-- Un turno de $30.000 entre 4, con una venta cargada al turno (agua $1.500 entre los jugadores 1 y 2,
-- Gatorade $2.500 del 1): cada uno paga su parte cuando quiere y con su medio.

begin;

create temp table resultados (n serial, caso text, ok boolean, detalle text) on commit drop;
create temp table ids (clave text primary key, valor text) on commit drop;
grant all on resultados, ids to authenticated, anon;
grant usage on sequence resultados_n_seq to authenticated, anon;

insert into ids values ('org', (select id::text from organizers where username = 'organizador-prueba'));
insert into complejos (id, dueno_id, reservas_habilitadas) values ('cprueba-dividido', (select valor::uuid from ids where clave = 'org'), true);
with c as (insert into canchas (complejo_id, nombre, apertura, cierre) values ('cprueba-dividido', 'Cancha 1', '00:00', '23:30') returning id)
insert into ids select 'cancha', id::text from c;

create or replace function pg_temp.libro(p_tipo text, p_id uuid) returns text language sql as $$
  select coalesce(string_agg(medio || ' ' || (monto / 100), ',' order by medio), 'nada') from movimientos where ref_tipo = p_tipo and ref_pago_id = p_id and anulado_at is null;
$$;
create or replace function pg_temp.descuadre() returns bigint language sql as $$
  select coalesce(sum(caja_hoy - libro), 0) from control_libro_caja() where dueno_id = (select valor::uuid from ids where clave = 'org') and mes = to_char(_fecha_ar(now()), 'YYYY-MM');
$$;
-- "debe" de cada jugador, en orden: "10750,750,7500,7500"
create or replace function pg_temp.deben(p_reserva uuid) returns text language sql as $$
  select string_agg(((j->>'debe')::numeric)::int::text, ',' order by (j->>'n')::int) from jsonb_array_elements(turno_dividido(p_reserva)->'jugadores') j;
$$;
insert into ids values ('descuadre', pg_temp.descuadre()::text);

select set_config('request.jwt.claims', json_build_object('sub', (select valor from ids where clave = 'org'), 'role', 'authenticated')::text, true);
do $$
declare
  v_org uuid := (select valor::uuid from ids where clave = 'org');
  v_cancha uuid := (select valor::uuid from ids where clave = 'cancha');
  d date := _fecha_ar(now());
  t uuid; t2 uuid; v uuid; v2 uuid; v3 uuid; agua uuid; gato uuid; caja uuid; x jsonb;
  turno_nuevo text := 'insert into reservas (complejo_id, cancha_id, fecha, inicio, fin, nombre, precio) values ($1, $2, $3, ($3 + make_time($4, 0, 0)) at time zone ''America/Argentina/Buenos_Aires'', ($3 + make_time($4, 30, 0)) at time zone ''America/Argentina/Buenos_Aires'', $5, $6) returning id';
begin
  caja := abrir_caja_conteo('cprueba-dividido', '{}');
  execute turno_nuevo into t using 'cprueba-dividido', v_cancha, d, 10, 'Partido', 30000;
  -- Lo que se cargó al turno desde el Mostrador hace una hora
  insert into ventas (complejo_id, subtotal, total, vendido_por, reserva_id, pendiente, created_at)
    values ('cprueba-dividido', 4000, 4000, v_org, t, 4000, now() - interval '1 hour') returning id into v;
  insert into venta_items (venta_id, complejo_id, descripcion, cantidad, precio_unitario) values (v, 'cprueba-dividido', 'Agua', 1, 1500) returning id into agua;
  insert into venta_items (venta_id, complejo_id, descripcion, cantidad, precio_unitario) values (v, 'cprueba-dividido', 'Gatorade', 1, 2500) returning id into gato;

  -- 1) Dividir entre 4: todo entre todos
  perform dividir_turno(t, 4);
  insert into resultados (caso, ok, detalle) values ('Entre 4: $7.500 de cancha + $1.000 de consumos cada uno',
    pg_temp.deben(t) = '8500,8500,8500,8500' and (select count(*) from turno_partes where reserva_id = t) = 4, pg_temp.deben(t));

  -- 2) El Gatorade es del 1 y el agua del 1 y el 2
  perform asignar_item_turno(gato, array[1]);
  perform asignar_item_turno(agua, array[2, 1]);
  insert into resultados (caso, ok, detalle) values ('Gatorade del 1 y agua entre el 1 y el 2: 10.750 / 8.250 / 7.500 / 7.500',
    pg_temp.deben(t) = '10750,8250,7500,7500', pg_temp.deben(t));
  perform nombrar_parte(t, 1, '  Juan ', null);
  insert into resultados (caso, ok) values ('El jugador 1 queda con nombre', (select nombre from turno_partes where reserva_id = t and n = 1) = 'Juan');

  -- 3) Un turno dividido no se cobra entero
  begin
    perform cobrar_turno_mostrador(t, '[{"medio": "efectivo", "monto": 34000}]');
    insert into resultados (caso, ok) values ('No se cobra entero desde el Mostrador', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('No se cobra entero desde el Mostrador', sqlerrm = 'turno_dividido', sqlerrm); end;
  begin
    update reservas set medio_pago = 'efectivo' where id = t;
    insert into resultados (caso, ok) values ('No se marca cobrado con un medio desde la agenda', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('No se marca cobrado con un medio desde la agenda', sqlerrm = 'turno_dividido', sqlerrm); end;
  begin
    perform cobrar_parte_turno(t, 2, '[{"medio": "efectivo", "monto": 1000}]');
    insert into resultados (caso, ok) values ('Si no paga justo lo que debe, no se cobra', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Si no paga justo lo que debe, no se cobra', sqlerrm = 'monto_no_coincide', sqlerrm); end;

  -- 4) Juan paga todo por Mercado Pago
  x := cobrar_parte_turno(t, 1, '[{"medio": "mercado_pago", "monto": 10750}]');
  insert into resultados (caso, ok, detalle) values ('Juan paga: $7.500 de cancha al libro y $3.250 como pago de la venta',
    (select sum(monto) from turno_pagos where reserva_id = t and parte = 1) = 7500
    and (select sum(monto) from venta_pagos where venta_id = v and parte = 1) = 3250
    and (select pendiente from ventas where id = v) = 750
    and pg_temp.libro('turno_parte', (select id from turno_pagos where reserva_id = t and parte = 1)) = 'mercado_pago 7500',
    x::text || ' / ' || pg_temp.deben(t));
  insert into resultados (caso, ok, detalle) values ('El turno todavía no queda cobrado', (select medio_pago is null from reservas where id = t), pg_temp.deben(t));

  -- 5) El 2 paga con dos medios: $5.000 efectivo y $3.250 transferencia
  perform cobrar_parte_turno(t, 2, '[{"medio": "efectivo", "monto": 5000}, {"medio": "transferencia", "monto": 3250}]');
  insert into resultados (caso, ok, detalle) values ('El 2 en dos medios: la cancha 5.000 + 2.500, el agua 750 por transferencia',
    (select string_agg(medio || ' ' || monto::int, ',' order by medio) from turno_pagos where reserva_id = t and parte = 2) = 'efectivo 5000,transferencia 2500'
    and (select string_agg(medio || ' ' || monto::int, ',') from venta_pagos where venta_id = v and parte = 2) = 'transferencia 750'
    and (select pendiente from ventas where id = v) = 0,
    pg_temp.deben(t));

  begin
    perform dividir_turno(t, 3);
    insert into resultados (caso, ok) values ('Con pagos no se cambia la cantidad de jugadores', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Con pagos no se cambia la cantidad de jugadores', sqlerrm = 'division_con_pagos', sqlerrm); end;
  begin
    perform deshacer_division(t);
    insert into resultados (caso, ok) values ('Con pagos no se deshace la división', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Con pagos no se deshace la división', sqlerrm = 'division_con_pagos', sqlerrm); end;

  -- 6) Pagan el 3 y el 4: la cancha queda paga entera
  perform cobrar_parte_turno(t, 3, '[{"medio": "debito", "monto": 7500}]');
  perform cobrar_parte_turno(t, 4, '[{"medio": "efectivo", "monto": 7500}]');
  insert into resultados (caso, ok, detalle) values ('Pagaron los 4: el turno queda "dividido" (cobrado) y nadie debe',
    (select medio_pago = 'dividido' and cobrado_por = v_org from reservas where id = t) and pg_temp.deben(t) = '0,0,0,0', pg_temp.deben(t));
  insert into resultados (caso, ok, detalle) values ('El turno no se cuenta dos veces: sin movimiento "turno", 5 de "turno_parte" por $30.000',
    pg_temp.libro('turno', t) = 'nada'
    and (select count(*) from movimientos m join turno_pagos p on p.id = m.ref_pago_id where m.ref_tipo = 'turno_parte' and m.anulado_at is null and p.reserva_id = t) = 5
    and (select sum(m.monto) / 100 from movimientos m join turno_pagos p on p.id = m.ref_pago_id where m.ref_tipo = 'turno_parte' and m.anulado_at is null and p.reserva_id = t) = 30000,
    pg_temp.libro('turno', t));
  insert into resultados (caso, ok, detalle) values ('Caja del día: $30.000 de turnos y $4.000 del mostrador',
    (_resumen_turno(caja)->'por_origen'->>'turnos')::numeric = 30000 and (_resumen_turno(caja)->'por_origen'->>'mostrador')::numeric = 4000
    and (_resumen_turno(caja)->>'efectivo_cobrado')::numeric = 12500,
    (_resumen_turno(caja))::text);
  insert into resultados (caso, ok, detalle) values ('El control del libro sigue cuadrando',
    pg_temp.descuadre() = (select valor::bigint from ids where clave = 'descuadre'), pg_temp.descuadre()::text);

  -- 7) El dueño anula lo del 4: vuelve a deber y el turno deja de estar cobrado
  perform anular_pagos_parte(t, 4);
  insert into resultados (caso, ok, detalle) values ('Anular lo del 4: debe 7.500 otra vez y el turno queda sin cobrar',
    pg_temp.deben(t) = '0,0,0,7500' and (select medio_pago is null from reservas where id = t)
    and (select count(*) from turno_pagos where reserva_id = t and parte = 4) = 0, pg_temp.deben(t));
  insert into resultados (caso, ok, detalle) values ('Y su movimiento queda anulado (el control sigue cuadrando)',
    pg_temp.descuadre() = (select valor::bigint from ids where clave = 'descuadre')
    and (select sum(m.monto) / 100 from movimientos m join turno_pagos p on p.id = m.ref_pago_id where m.ref_tipo = 'turno_parte' and m.anulado_at is null and p.reserva_id = t) = 22500,
    pg_temp.descuadre()::text);

  -- 8) Otro consumo cargado después: se reparte entre los 4; no se puede pagar "sin decir de quién"
  insert into ventas (complejo_id, subtotal, total, vendido_por, reserva_id, pendiente, created_at)
    values ('cprueba-dividido', 2000, 2000, v_org, t, 2000, now() - interval '10 minutes') returning id into v2;
  insert into venta_items (venta_id, complejo_id, descripcion, cantidad, precio_unitario) values (v2, 'cprueba-dividido', 'Pelotas', 1, 2000);
  insert into resultados (caso, ok, detalle) values ('Un consumo nuevo se reparte entre los 4 (500 cada uno)', pg_temp.deben(t) = '500,500,500,8000', pg_temp.deben(t));
  begin
    insert into venta_pagos (venta_id, complejo_id, medio, monto) values (v2, 'cprueba-dividido', 'efectivo', 2000);
    insert into resultados (caso, ok) values ('Los consumos de un turno dividido no se pagan sin decir de quién', false);
  exception when others then insert into resultados (caso, ok, detalle) values ('Los consumos de un turno dividido no se pagan sin decir de quién', sqlerrm = 'turno_dividido', sqlerrm); end;
  -- Una venta nueva cargada al turno y pagada en el momento sí (es una venta del Mostrador como cualquier otra)
  insert into ventas (complejo_id, subtotal, total, vendido_por, reserva_id, pendiente) values ('cprueba-dividido', 1000, 1000, v_org, t, 0) returning id into v3;
  insert into venta_pagos (venta_id, complejo_id, medio, monto) values (v3, 'cprueba-dividido', 'efectivo', 1000);
  insert into resultados (caso, ok) values ('Una venta nueva pagada en el momento se carga igual', (select count(*) from venta_pagos where venta_id = v3) = 1);

  -- 9) Un turno sin dividir sigue como siempre
  execute turno_nuevo into t2 using 'cprueba-dividido', v_cancha, d, 12, 'Normal', 20000;
  update reservas set medio_pago = 'efectivo' where id = t2;
  insert into resultados (caso, ok, detalle) values ('Un turno sin dividir se cobra como siempre', pg_temp.libro('turno', t2) = 'efectivo 20000', pg_temp.libro('turno', t2));
  insert into resultados (caso, ok, detalle) values ('turno_dividido de un turno sin dividir: partes null', (turno_dividido(t2)->>'partes') is null, turno_dividido(t2)::text);
end $$;

reset role;
select count(*) as casos, bool_and(ok) as todo_ok, string_agg(case when not ok then caso || ' (' || coalesce(detalle, '') || ')' end, ' | ') as fallan from resultados;
rollback;
