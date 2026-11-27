-- Turno dividido, etapa 3 (27/11/2026): la parte de un jugador pasa a su cuenta de cliente.
--
-- Si un jugador no paga en el momento, lo que debe (su parte de la cancha + sus consumos) pasa a su
-- cuenta como UN consumo ("Turno 27/11 21:00 · su parte") y su parte del turno queda saldada. La
-- plata entra después, cuando paga la cuenta (cuenta_pagos, como siempre): por eso pasar a cuenta no
-- va al libro de caja ni a la caja del día.
--
-- - turno_a_cuenta: lo que se pasó a la cuenta, por jugador: una fila para la cancha (venta_id null) y
--   una por cada venta de la que tenía parte. Todas apuntan al consumo de la cuenta.
-- - Si se anula ese consumo de la cuenta (o se borra la cuenta), la parte vuelve a deberse en el
--   turno solo (disparador).
-- - pasar_parte_a_cuenta(p_reserva, p_parte, p_cuenta): devuelve el monto pasado.
-- - anular_pagos_parte (solo el dueño) ahora también deshace lo pasado a cuenta.
--
-- Se corre una vez en Supabase > SQL Editor (primero en el proyecto de PRUEBA), después de 20261060.
-- Prueba: supabase/pruebas/parte_a_cuenta.sql. Vuelta atrás: al final.

create table if not exists public.turno_a_cuenta (
  id uuid primary key default gen_random_uuid(),
  reserva_id uuid not null references public.reservas(id) on delete cascade,
  complejo_id text not null,
  parte smallint not null check (parte between 1 and 8),
  venta_id uuid references public.ventas(id) on delete cascade, -- null = la parte de la cancha
  monto numeric(12, 2) not null check (monto > 0),
  cuenta_id uuid not null references public.cuentas(id) on delete cascade,
  consumo_id uuid not null references public.cuenta_consumos(id) on delete cascade,
  pasado_por uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists turno_a_cuenta_por_reserva on public.turno_a_cuenta (reserva_id);
create index if not exists turno_a_cuenta_por_consumo on public.turno_a_cuenta (consumo_id);

alter table public.turno_a_cuenta enable row level security;
revoke all on public.turno_a_cuenta from public, anon, authenticated;
grant select on public.turno_a_cuenta to authenticated;
drop policy if exists "Ven lo pasado a cuenta quienes manejan los turnos" on public.turno_a_cuenta;
create policy "Ven lo pasado a cuenta quienes manejan los turnos" on public.turno_a_cuenta for select to authenticated
  using (public.puede_turnos_consumos(complejo_id));

-- ============================================================
-- Lo pagado por un jugador: en plata o pasado a su cuenta
-- ============================================================

create or replace function public._pagado_venta_parte(p_venta uuid, p_parte int) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select sum(monto) from venta_pagos where venta_id = p_venta and parte = p_parte), 0)
       + coalesce((select sum(monto) from turno_a_cuenta where venta_id = p_venta and parte = p_parte), 0);
$$;
revoke all on function public._pagado_venta_parte(uuid, int) from public, anon, authenticated;

create or replace function public._cancha_pagada(p_reserva uuid, p_parte int default null) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select sum(monto) from turno_pagos where reserva_id = p_reserva and (p_parte is null or parte = p_parte)), 0)
       + coalesce((select sum(monto) from turno_a_cuenta where reserva_id = p_reserva and venta_id is null and (p_parte is null or parte = p_parte)), 0);
$$;
revoke all on function public._cancha_pagada(uuid, int) from public, anon, authenticated;

-- El turno queda "dividido" (cobrado) cuando la cancha está saldada entre todos, y deja de estarlo si no
create or replace function public._cerrar_cancha_dividida(p_reserva uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r reservas%rowtype; v_pagado numeric;
begin
  select * into r from reservas where id = p_reserva;
  if not found or r.partes is null then return; end if;
  v_pagado := public._cancha_pagada(p_reserva);
  if r.medio_pago is null and coalesce(r.precio, 0) > 0 and v_pagado >= r.precio then
    update reservas set medio_pago = 'dividido' where id = r.id;
  elsif r.medio_pago = 'dividido' and v_pagado < coalesce(r.precio, 0) then
    update reservas set medio_pago = null where id = r.id;
  end if;
end; $$;
revoke all on function public._cerrar_cancha_dividida(uuid) from public, anon, authenticated;

create or replace function public._division_con_pagos(p_reserva uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from turno_pagos where reserva_id = p_reserva)
      or exists (select 1 from turno_a_cuenta where reserva_id = p_reserva)
      or exists (select 1 from venta_pagos p join ventas v on v.id = p.venta_id where v.reserva_id = p_reserva and p.parte is not null);
$$;

-- Ahora con lo pasado a cuenta (y "a_cuenta" por jugador)
drop function if exists public._partes_turno(uuid);
create function public._partes_turno(p_reserva uuid)
returns table (parte smallint, cancha numeric, cancha_pagado numeric, consumos numeric, consumos_pagado numeric, consumos_debe numeric, a_cuenta numeric)
language sql stable security definer set search_path = public as $$
  with r as (
    select id, partes, case when medio_pago is null or medio_pago = 'dividido' then coalesce(precio, 0) else 0 end as cancha
    from reservas where id = p_reserva and partes is not null
  ),
  jug as (select g::smallint as parte from r, generate_series(1, r.partes) g),
  cv as (
    select c.parte, c.venta_id, c.cuota, public._pagado_venta_parte(c.venta_id, c.parte) as pagado, v.pendiente
    from public._consumos_partes(p_reserva) c
    join ventas v on v.id = c.venta_id
  )
  select j.parte,
         public._cuota(r.cancha, r.partes, j.parte),
         public._cancha_pagada(r.id, j.parte),
         coalesce((select sum(cv.cuota) from cv where cv.parte = j.parte), 0),
         coalesce((select sum(cv.pagado) from cv where cv.parte = j.parte), 0),
         coalesce((select sum(least(greatest(cv.cuota - cv.pagado, 0), cv.pendiente)) from cv where cv.parte = j.parte), 0),
         coalesce((select sum(a.monto) from turno_a_cuenta a where a.reserva_id = r.id and a.parte = j.parte), 0)
  from jug j cross join r
  order by j.parte;
$$;
revoke all on function public._partes_turno(uuid) from public, anon, authenticated;

-- ============================================================
-- Pasar la parte de un jugador a su cuenta
-- ============================================================

create or replace function public.pasar_parte_a_cuenta(p_reserva uuid, p_parte int, p_cuenta uuid)
returns numeric
language plpgsql security definer set search_path = public as $$
declare
  r reservas%rowtype;
  p record;
  c record;
  v_cuenta cuentas%rowtype;
  v_cancha numeric;
  v_total numeric;
  v_consumo uuid;
  v_monto numeric;
begin
  select * into r from reservas where id = p_reserva for update;
  if not found or r.tipo <> 'turno' or r.estado <> 'confirmada' or r.partes is null then raise exception 'turno_invalido'; end if;
  if not public.puede_turnos_consumos(r.complejo_id) then raise exception 'no_autorizado'; end if;
  if p_parte is null or p_parte not between 1 and r.partes then raise exception 'datos_invalidos'; end if;
  select * into v_cuenta from cuentas where id = p_cuenta and complejo_id = r.complejo_id;
  if not found then raise exception 'cuenta_invalida'; end if;

  select * into p from public._partes_turno(p_reserva) x where x.parte = p_parte;
  v_cancha := greatest(p.cancha - p.cancha_pagado, 0);
  v_total := v_cancha + p.consumos_debe;
  if v_total = 0 then raise exception 'nada_para_cobrar'; end if;

  insert into cuenta_consumos (complejo_id, cuenta_id, descripcion, cantidad, precio_unitario)
  values (r.complejo_id, p_cuenta,
          left('Turno ' || to_char(r.fecha, 'DD/MM') || ' ' || to_char(r.inicio at time zone 'America/Argentina/Buenos_Aires', 'HH24:MI') || ' · su parte', 60),
          1, v_total)
  returning id into v_consumo;

  if v_cancha > 0 then
    insert into turno_a_cuenta (reserva_id, complejo_id, parte, venta_id, monto, cuenta_id, consumo_id)
    values (r.id, r.complejo_id, p_parte, null, v_cancha, p_cuenta, v_consumo);
  end if;
  for c in
    select x.venta_id, x.cuota from public._consumos_partes(p_reserva) x join ventas ve on ve.id = x.venta_id
    where x.parte = p_parte order by ve.created_at
  loop
    select least(greatest(c.cuota - public._pagado_venta_parte(c.venta_id, p_parte), 0), pendiente) into v_monto
    from ventas where id = c.venta_id for update;
    continue when v_monto <= 0;
    insert into turno_a_cuenta (reserva_id, complejo_id, parte, venta_id, monto, cuenta_id, consumo_id)
    values (r.id, r.complejo_id, p_parte, c.venta_id, v_monto, p_cuenta, v_consumo);
    update ventas set pendiente = pendiente - v_monto where id = c.venta_id;
  end loop;

  -- La parte queda a nombre de esa cuenta
  update turno_partes set cuenta_id = p_cuenta, nombre = coalesce(nombre, left(v_cuenta.nombre, 40))
  where reserva_id = r.id and n = p_parte;
  perform public._cerrar_cancha_dividida(r.id);
  return v_total;
end; $$;
revoke all on function public.pasar_parte_a_cuenta(uuid, int, uuid) from public, anon;
grant execute on function public.pasar_parte_a_cuenta(uuid, int, uuid) to authenticated;

-- Si se anula el consumo de la cuenta (o se borra lo pasado), la parte vuelve a deberse en el turno
create or replace function public.turno_a_cuenta_borrado() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.venta_id is not null then
    update ventas set pendiente = pendiente + old.monto where id = old.venta_id and not anulada;
  end if;
  perform public._cerrar_cancha_dividida(old.reserva_id);
  return old;
end; $$;
drop trigger if exists turno_a_cuenta_borrado on public.turno_a_cuenta;
create trigger turno_a_cuenta_borrado after delete on public.turno_a_cuenta
  for each row execute function public.turno_a_cuenta_borrado();

-- ============================================================
-- Cobrar y anular, con lo pasado a cuenta
-- ============================================================

create or replace function public.cobrar_parte_turno(p_reserva uuid, p_parte int, p_pagos jsonb)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  r reservas%rowtype;
  p record;
  c record;
  v ventas%rowtype;
  v_medios text[];
  v_montos numeric[];
  v_cancha numeric;
  v_consumos numeric;
  v_falta numeric;
  v_parte numeric;
  v_resto numeric;
  i int;
begin
  select * into r from reservas where id = p_reserva for update;
  if not found or r.tipo <> 'turno' or r.estado <> 'confirmada' or r.partes is null then raise exception 'turno_invalido'; end if;
  if not public.puede_turnos_consumos(r.complejo_id) then raise exception 'no_autorizado'; end if;
  if p_parte is null or p_parte not between 1 and r.partes then raise exception 'datos_invalidos'; end if;
  select medios, montos into v_medios, v_montos from _pagos_validos(p_pagos);

  select * into p from public._partes_turno(p_reserva) x where x.parte = p_parte;
  v_cancha := greatest(p.cancha - p.cancha_pagado, 0);
  v_consumos := p.consumos_debe;
  if v_cancha + v_consumos = 0 then raise exception 'nada_para_cobrar'; end if;
  if (select sum(m) from unnest(v_montos) m) <> v_cancha + v_consumos then raise exception 'monto_no_coincide'; end if;

  v_falta := v_cancha;
  for i in 1 .. cardinality(v_medios) loop
    exit when v_falta = 0;
    continue when v_montos[i] = 0;
    v_parte := least(v_falta, v_montos[i]);
    insert into turno_pagos (reserva_id, complejo_id, parte, medio, monto) values (r.id, r.complejo_id, p_parte, v_medios[i], v_parte);
    v_montos[i] := v_montos[i] - v_parte;
    v_falta := v_falta - v_parte;
  end loop;

  for c in
    select x.venta_id, x.cuota from public._consumos_partes(p_reserva) x join ventas ve on ve.id = x.venta_id
    where x.parte = p_parte order by ve.created_at
  loop
    select * into v from ventas where id = c.venta_id for update;
    v_resto := least(greatest(c.cuota - public._pagado_venta_parte(c.venta_id, p_parte), 0), v.pendiente);
    continue when v_resto <= 0;
    for i in 1 .. cardinality(v_medios) loop
      exit when v_resto = 0;
      continue when v_montos[i] = 0;
      v_parte := least(v_resto, v_montos[i]);
      insert into venta_pagos (venta_id, complejo_id, medio, monto, parte) values (v.id, v.complejo_id, v_medios[i], v_parte, p_parte);
      update ventas set pendiente = pendiente - v_parte where id = v.id;
      v_montos[i] := v_montos[i] - v_parte;
      v_resto := v_resto - v_parte;
    end loop;
  end loop;

  perform public._cerrar_cancha_dividida(r.id);
  return jsonb_build_object('cancha', v_cancha, 'consumos', v_consumos);
end; $$;

create or replace function public.anular_pagos_parte(p_reserva uuid, p_parte int)
returns void
language plpgsql security definer set search_path = public as $$
declare r reservas%rowtype; x record;
begin
  select * into r from reservas where id = p_reserva for update;
  if not found or r.partes is null then raise exception 'turno_invalido'; end if;
  if not public.es_dueno_complejo(r.complejo_id) then raise exception 'no_autorizado'; end if;
  delete from turno_pagos where reserva_id = p_reserva and parte = p_parte;
  for x in select vp.id, vp.venta_id, vp.monto from venta_pagos vp join ventas v on v.id = vp.venta_id
           where v.reserva_id = p_reserva and vp.parte = p_parte loop
    update ventas set pendiente = pendiente + x.monto where id = x.venta_id;
    delete from venta_pagos where id = x.id;
  end loop;
  -- Lo pasado a la cuenta: se anula el consumo de la cuenta (el disparador devuelve la deuda al turno)
  delete from cuenta_consumos where id in (select consumo_id from turno_a_cuenta where reserva_id = p_reserva and parte = p_parte);
  perform public._cerrar_cancha_dividida(r.id);
end; $$;

-- El estado para la pantalla, con lo pasado a cuenta (y el nombre de la cuenta)
create or replace function public.turno_dividido(p_reserva uuid)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r reservas%rowtype;
begin
  select * into r from reservas where id = p_reserva;
  if not found then raise exception 'turno_invalido'; end if;
  if not public.puede_turnos_consumos(r.complejo_id) then raise exception 'no_autorizado'; end if;
  if r.partes is null then return jsonb_build_object('partes', null); end if;
  return jsonb_build_object(
    'partes', r.partes,
    'precio', r.precio,
    'cancha_aparte', r.medio_pago is not null and r.medio_pago <> 'dividido',
    'jugadores', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'n', x.parte, 'nombre', tp.nombre, 'cuenta_id', tp.cuenta_id, 'cuenta_nombre', cu.nombre,
        'cancha', x.cancha, 'cancha_pagado', x.cancha_pagado,
        'consumos', x.consumos, 'consumos_pagado', x.consumos_pagado, 'a_cuenta', x.a_cuenta,
        'debe', greatest(x.cancha - x.cancha_pagado, 0) + x.consumos_debe,
        'medios', (select coalesce(jsonb_agg(distinct m.medio), '[]'::jsonb) from (
                     select medio from turno_pagos where reserva_id = r.id and parte = x.parte
                     union select vp.medio from venta_pagos vp join ventas v on v.id = vp.venta_id where v.reserva_id = r.id and vp.parte = x.parte
                     union select 'cuenta' from turno_a_cuenta where reserva_id = r.id and parte = x.parte) m)
      ) order by x.parte), '[]'::jsonb)
      from public._partes_turno(p_reserva) x
      left join turno_partes tp on tp.reserva_id = r.id and tp.n = x.parte
      left join cuentas cu on cu.id = tp.cuenta_id
    ),
    'items', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', i.id, 'venta_id', i.venta_id, 'descripcion', i.descripcion, 'cantidad', i.cantidad,
        'monto', round(i.cantidad * i.precio_unitario, 2), 'partes', a.partes
      ) order by v.created_at, i.id), '[]'::jsonb)
      from venta_items i join ventas v on v.id = i.venta_id
      left join turno_item_partes a on a.venta_item_id = i.id
      where v.reserva_id = r.id and not v.anulada
    )
  );
end; $$;

-- ============================================================
-- Vuelta atrás (si hiciera falta):
--   drop trigger if exists turno_a_cuenta_borrado on public.turno_a_cuenta; drop function if exists public.turno_a_cuenta_borrado();
--   drop function if exists public.pasar_parte_a_cuenta(uuid, int, uuid), public._cerrar_cancha_dividida(uuid),
--     public._cancha_pagada(uuid, int), public._pagado_venta_parte(uuid, int);
--   drop table if exists public.turno_a_cuenta;
--   (y volver a correr de 20261060: _division_con_pagos, _partes_turno (drop antes), cobrar_parte_turno, anular_pagos_parte y turno_dividido)
-- ============================================================
