-- Turno dividido entre los jugadores (27/11/2026), etapa 1: la base.
--
-- Un turno de pádel lo pagan 4 (o 2, 3…): cada uno su parte de la cancha y lo que consumió; lo
-- compartido (una agua entre 2) se divide entre los que lo tomaron. Cada uno paga cuando quiere y con
-- su medio; lo que no se paga queda pendiente en su parte.
--
-- - reservas.partes: en cuántos se divide (null = no está dividido, todo como antes).
-- - turno_partes: los jugadores (1..N) con nombre y cuenta de cliente opcionales.
-- - turno_item_partes: entre quiénes va cada producto cargado al turno (sin fila = entre todos).
-- - turno_pagos: los pagos de la parte de la cancha de cada jugador (uno por medio). Cada uno va al
--   libro de caja (ref_tipo 'turno_parte') y a la caja del día de quien lo cobró.
-- - venta_pagos.parte: lo que paga un jugador de los consumos va como pago de esas ventas (como
--   siempre), marcado con su número.
-- - Cuando la cancha queda paga entera, el turno queda con medio_pago = 'dividido': se ve cobrado en
--   todos lados pero el libro y la caja del día no lo cuentan (la plata ya está en turno_pagos).
-- - Un turno dividido no se puede cobrar entero (ni la cancha con un medio, ni los consumos sin decir
--   de quién son): error 'turno_dividido'.
--
-- Funciones: dividir_turno, nombrar_parte, asignar_item_turno, deshacer_division, cobrar_parte_turno,
-- anular_pagos_parte (solo el dueño) y turno_dividido (el estado para la pantalla).
--
-- Se corre una vez en Supabase > SQL Editor (primero en el proyecto de PRUEBA), después de 20261059.
-- Prueba: supabase/pruebas/turno_dividido.sql. Vuelta atrás: al final.

-- ============================================================
-- 1. Tablas
-- ============================================================

alter table public.reservas add column if not exists partes smallint check (partes is null or partes between 2 and 8);

alter table public.reservas drop constraint if exists reservas_medio_pago_check;
alter table public.reservas add constraint reservas_medio_pago_check
  check (medio_pago is null or medio_pago in ('efectivo', 'mercado_pago', 'transferencia', 'debito', 'bonificado', 'dividido'));

create table if not exists public.turno_partes (
  reserva_id uuid not null references public.reservas(id) on delete cascade,
  complejo_id text not null,
  n smallint not null check (n between 1 and 8),
  nombre text check (nombre is null or char_length(btrim(nombre)) between 1 and 40),
  cuenta_id uuid references public.cuentas(id) on delete set null,
  primary key (reserva_id, n)
);

create table if not exists public.turno_item_partes (
  venta_item_id uuid primary key references public.venta_items(id) on delete cascade,
  reserva_id uuid not null references public.reservas(id) on delete cascade,
  complejo_id text not null,
  partes smallint[] not null check (cardinality(partes) >= 1)
);
create index if not exists turno_item_partes_por_reserva on public.turno_item_partes (reserva_id);

create table if not exists public.turno_pagos (
  id uuid primary key default gen_random_uuid(),
  reserva_id uuid not null references public.reservas(id) on delete cascade,
  complejo_id text not null,
  parte smallint not null check (parte between 1 and 8),
  medio text not null check (medio in ('efectivo', 'transferencia', 'mercado_pago', 'debito', 'credito')),
  monto numeric(12, 2) not null check (monto > 0 and monto < 100000000),
  cobrado_por uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists turno_pagos_por_reserva on public.turno_pagos (reserva_id);
create index if not exists turno_pagos_por_complejo on public.turno_pagos (complejo_id, created_at);

alter table public.venta_pagos add column if not exists parte smallint check (parte is null or parte between 1 and 8);

alter table public.turno_partes enable row level security;
alter table public.turno_item_partes enable row level security;
alter table public.turno_pagos enable row level security;
revoke all on public.turno_partes, public.turno_item_partes, public.turno_pagos from public, anon, authenticated;
grant select on public.turno_partes, public.turno_item_partes, public.turno_pagos to authenticated;
drop policy if exists "Ven las partes quienes manejan los turnos" on public.turno_partes;
create policy "Ven las partes quienes manejan los turnos" on public.turno_partes for select to authenticated
  using (public.puede_turnos_consumos(complejo_id));
drop policy if exists "Ven el reparto quienes manejan los turnos" on public.turno_item_partes;
create policy "Ven el reparto quienes manejan los turnos" on public.turno_item_partes for select to authenticated
  using (public.puede_turnos_consumos(complejo_id));
drop policy if exists "Ven los pagos quienes manejan los turnos" on public.turno_pagos;
create policy "Ven los pagos quienes manejan los turnos" on public.turno_pagos for select to authenticated
  using (public.puede_turnos_consumos(complejo_id));

alter table public.movimientos drop constraint if exists movimientos_ref_tipo_check;
alter table public.movimientos add constraint movimientos_ref_tipo_check check (ref_tipo in ('inscripcion', 'turno', 'turno2', 'turno_parte', 'cuenta', 'venta', 'caja_dia',
  'cuota_clase', 'pago_profe', 'compra', 'caja_vieja', 'caja_apertura', 'caja_cierre', 'devolucion'));

-- ============================================================
-- 2. Protecciones
-- ============================================================

-- Un turno dividido no se cobra entero: 'dividido' lo pone cobrar_parte_turno y solo si está dividido
create or replace function public.reserva_division_protegida() returns trigger
language plpgsql as $$
begin
  if new.medio_pago is not distinct from old.medio_pago and new.partes is not distinct from old.partes then return new; end if;
  if new.medio_pago = 'dividido' and new.partes is null then raise exception 'turno_dividido'; end if;
  if new.partes is not null and new.medio_pago is distinct from old.medio_pago
     and new.medio_pago is not null and new.medio_pago <> 'dividido' then
    raise exception 'turno_dividido';
  end if;
  return new;
end; $$;
drop trigger if exists reserva_division_protegida on public.reservas;
create trigger reserva_division_protegida before update of medio_pago, partes on public.reservas
  for each row execute function public.reserva_division_protegida();

-- Los consumos de un turno dividido se pagan diciendo de quién son (venta_pagos.parte). Una venta
-- nueva cargada al turno y pagada en el momento (misma transacción) sí puede pagarse sin parte.
create or replace function public.venta_pago_turno_dividido() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.parte is null and exists (
    select 1 from ventas v join reservas r on r.id = v.reserva_id
    where v.id = new.venta_id and r.partes is not null and v.created_at < now()
  ) then
    raise exception 'turno_dividido';
  end if;
  return new;
end; $$;
drop trigger if exists venta_pago_turno_dividido on public.venta_pagos;
create trigger venta_pago_turno_dividido before insert on public.venta_pagos
  for each row execute function public.venta_pago_turno_dividido();

-- Cobrar en efectivo exige la caja del día abierta (la misma regla que el resto de los cobros)
drop trigger if exists exigir_caja_efectivo on public.turno_pagos;
create trigger exigir_caja_efectivo before insert on public.turno_pagos
  for each row execute function public.exigir_caja_efectivo();

-- ============================================================
-- 3. Cuánto le toca a cada uno
-- ============================================================

-- La parte k de n de un total, en centavos: las primeras redondean para abajo y la última se lleva
-- lo que sobra (así suman exacto)
create or replace function public._cuota(p_total numeric, p_n int, p_k int) returns numeric
language sql immutable as $$
  select case when p_k < p_n then floor(p_total * 100 / p_n) / 100
              else p_total - (p_n - 1) * (floor(p_total * 100 / p_n) / 100) end;
$$;

-- Lo que le toca a cada jugador de cada venta cargada al turno: cada producto (con el descuento o
-- recargo de su venta repartido) entre los jugadores que lo comparten, o entre todos
create or replace function public._consumos_partes(p_reserva uuid)
returns table (parte smallint, venta_id uuid, cuota numeric)
language sql stable security definer set search_path = public as $$
  with r as (select partes from reservas where id = p_reserva and partes is not null),
  base as (
    select i.id, i.venta_id, v.total,
           round(i.cantidad * i.precio_unitario * case when v.subtotal > 0 then v.total / v.subtotal else 0 end, 2) as monto,
           row_number() over (partition by i.venta_id order by i.id) as rn,
           coalesce(a.partes, (select array_agg(g::smallint order by g) from generate_series(1, r.partes) g)) as partes
    from venta_items i
    join ventas v on v.id = i.venta_id
    cross join r
    left join turno_item_partes a on a.venta_item_id = i.id
    where v.reserva_id = p_reserva and not v.anulada
  ),
  items as (
    -- El redondeo de cada producto se corrige en el primero, para que la venta sume su total
    select id, venta_id, partes,
           monto + case when rn = 1 then total - sum(monto) over (partition by venta_id) else 0 end as monto
    from base
  ),
  reparto as (
    select it.venta_id, p.parte, public._cuota(it.monto, cardinality(it.partes), p.k::int) as cuota
    from items it cross join lateral unnest(it.partes) with ordinality as p(parte, k)
  )
  select x.parte, x.venta_id, sum(x.cuota) from reparto x, r where x.parte <= r.partes group by x.parte, x.venta_id;
$$;
revoke all on function public._consumos_partes(uuid) from public, anon, authenticated;

-- Por jugador: cancha (lo que le toca y lo que pagó) y consumos (lo que le toca, lo que pagó y lo que
-- debe de verdad: no más de lo que todavía se debe de cada venta)
create or replace function public._partes_turno(p_reserva uuid)
returns table (parte smallint, cancha numeric, cancha_pagado numeric, consumos numeric, consumos_pagado numeric, consumos_debe numeric)
language sql stable security definer set search_path = public as $$
  with r as (
    select id, partes, case when medio_pago is null or medio_pago = 'dividido' then coalesce(precio, 0) else 0 end as cancha
    from reservas where id = p_reserva and partes is not null
  ),
  jug as (select g::smallint as parte from r, generate_series(1, r.partes) g),
  pv as (  -- lo que pagó cada jugador de cada venta
    select p.parte, p.venta_id, sum(p.monto) as pagado
    from venta_pagos p join ventas v on v.id = p.venta_id
    where v.reserva_id = p_reserva and not v.anulada and p.parte is not null
    group by p.parte, p.venta_id
  ),
  cv as (
    select c.parte, c.venta_id, c.cuota, coalesce(pv.pagado, 0) as pagado,
           least(greatest(c.cuota - coalesce(pv.pagado, 0), 0), v.pendiente) as debe
    from public._consumos_partes(p_reserva) c
    join ventas v on v.id = c.venta_id
    left join pv on pv.parte = c.parte and pv.venta_id = c.venta_id
  )
  select j.parte,
         public._cuota(r.cancha, r.partes, j.parte),
         coalesce((select sum(t.monto) from turno_pagos t where t.reserva_id = r.id and t.parte = j.parte), 0),
         coalesce((select sum(cv.cuota) from cv where cv.parte = j.parte), 0),
         coalesce((select sum(cv.pagado) from cv where cv.parte = j.parte), 0),
         coalesce((select sum(cv.debe) from cv where cv.parte = j.parte), 0)
  from jug j cross join r
  order by j.parte;
$$;
revoke all on function public._partes_turno(uuid) from public, anon, authenticated;

-- ¿Ya pagó algún jugador?
create or replace function public._division_con_pagos(p_reserva uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from turno_pagos where reserva_id = p_reserva)
      or exists (select 1 from venta_pagos p join ventas v on v.id = p.venta_id where v.reserva_id = p_reserva and p.parte is not null);
$$;
revoke all on function public._division_con_pagos(uuid) from public, anon, authenticated;

-- ============================================================
-- 4. Dividir, nombrar, repartir, deshacer
-- ============================================================

create or replace function public.dividir_turno(p_reserva uuid, p_partes int)
returns void
language plpgsql security definer set search_path = public as $$
declare r reservas%rowtype;
begin
  select * into r from reservas where id = p_reserva for update;
  if not found or r.tipo <> 'turno' or r.estado <> 'confirmada' then raise exception 'turno_invalido'; end if;
  if not public.puede_turnos_consumos(r.complejo_id) then raise exception 'no_autorizado'; end if;
  if p_partes is null or p_partes not between 2 and 8 then raise exception 'datos_invalidos'; end if;
  if r.partes is not distinct from p_partes::smallint then return; end if;
  if r.partes is not null and public._division_con_pagos(p_reserva) then raise exception 'division_con_pagos'; end if;
  update reservas set partes = p_partes where id = p_reserva;
  delete from turno_partes where reserva_id = p_reserva and n > p_partes;
  insert into turno_partes (reserva_id, complejo_id, n)
    select p_reserva, r.complejo_id, g from generate_series(1, p_partes) g
    on conflict (reserva_id, n) do nothing;
  -- Con otra cantidad de jugadores, el reparto de los productos vuelve a "entre todos"
  delete from turno_item_partes where reserva_id = p_reserva;
end; $$;

create or replace function public.nombrar_parte(p_reserva uuid, p_parte int, p_nombre text, p_cuenta uuid default null)
returns void
language plpgsql security definer set search_path = public as $$
declare r reservas%rowtype;
begin
  select * into r from reservas where id = p_reserva;
  if not found or r.partes is null then raise exception 'turno_invalido'; end if;
  if not public.puede_turnos_consumos(r.complejo_id) then raise exception 'no_autorizado'; end if;
  if p_parte is null or p_parte not between 1 and r.partes then raise exception 'datos_invalidos'; end if;
  if p_cuenta is not null and not exists (select 1 from cuentas where id = p_cuenta and complejo_id = r.complejo_id) then
    raise exception 'datos_invalidos';
  end if;
  update turno_partes set nombre = nullif(left(btrim(coalesce(p_nombre, '')), 40), ''), cuenta_id = p_cuenta
  where reserva_id = p_reserva and n = p_parte;
end; $$;

-- p_partes null, vacío o todos = entre todos
create or replace function public.asignar_item_turno(p_item uuid, p_partes int[])
returns void
language plpgsql security definer set search_path = public as $$
declare r reservas%rowtype; v_partes smallint[];
begin
  select res.* into r from venta_items i join ventas v on v.id = i.venta_id join reservas res on res.id = v.reserva_id
  where i.id = p_item and not v.anulada;
  if not found or r.partes is null then raise exception 'turno_invalido'; end if;
  if not public.puede_turnos_consumos(r.complejo_id) then raise exception 'no_autorizado'; end if;
  select array_agg(distinct x::smallint order by x::smallint) into v_partes from unnest(coalesce(p_partes, '{}')) x;
  if v_partes is not null and exists (select 1 from unnest(v_partes) x where x not between 1 and r.partes) then
    raise exception 'datos_invalidos';
  end if;
  if v_partes is null or cardinality(v_partes) = r.partes then
    delete from turno_item_partes where venta_item_id = p_item;
  else
    insert into turno_item_partes (venta_item_id, reserva_id, complejo_id, partes) values (p_item, r.id, r.complejo_id, v_partes)
    on conflict (venta_item_id) do update set partes = excluded.partes;
  end if;
end; $$;

create or replace function public.deshacer_division(p_reserva uuid)
returns void
language plpgsql security definer set search_path = public as $$
declare r reservas%rowtype;
begin
  select * into r from reservas where id = p_reserva for update;
  if not found or r.partes is null then return; end if;
  if not public.puede_turnos_consumos(r.complejo_id) then raise exception 'no_autorizado'; end if;
  if public._division_con_pagos(p_reserva) then raise exception 'division_con_pagos'; end if;
  delete from turno_item_partes where reserva_id = p_reserva;
  delete from turno_partes where reserva_id = p_reserva;
  update reservas set partes = null where id = p_reserva;
end; $$;

-- ============================================================
-- 5. Cobrar la parte de un jugador (cancha + sus consumos), con uno o varios medios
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

  -- La cancha primero, repartida entre los medios en el orden que vienen (el de más plata primero)
  v_falta := v_cancha;
  for i in 1 .. cardinality(v_medios) loop
    exit when v_falta = 0;
    continue when v_montos[i] = 0;
    v_parte := least(v_falta, v_montos[i]);
    insert into turno_pagos (reserva_id, complejo_id, parte, medio, monto) values (r.id, r.complejo_id, p_parte, v_medios[i], v_parte);
    v_montos[i] := v_montos[i] - v_parte;
    v_falta := v_falta - v_parte;
  end loop;

  -- Después sus consumos, venta por venta, como pagos de esas ventas marcados con su número
  for c in
    select x.venta_id, least(greatest(x.cuota - coalesce((select sum(vp.monto) from venta_pagos vp where vp.venta_id = x.venta_id and vp.parte = p_parte), 0), 0), ve.pendiente) as debe
    from public._consumos_partes(p_reserva) x join ventas ve on ve.id = x.venta_id
    where x.parte = p_parte
    order by ve.created_at
  loop
    continue when c.debe <= 0;
    select * into v from ventas where id = c.venta_id for update;
    v_resto := least(c.debe, v.pendiente);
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

  -- Cancha paga entera entre todos: el turno queda cobrado ("dividido")
  if r.medio_pago is null and coalesce(r.precio, 0) > 0
     and (select coalesce(sum(monto), 0) from turno_pagos where reserva_id = r.id) >= r.precio then
    update reservas set medio_pago = 'dividido' where id = r.id;
  end if;
  return jsonb_build_object('cancha', v_cancha, 'consumos', v_consumos);
end; $$;

-- Deshacer lo que pagó un jugador (cancha y consumos). Solo el dueño, como des-cobrar un turno.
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
  if r.medio_pago = 'dividido' and (select coalesce(sum(monto), 0) from turno_pagos where reserva_id = r.id) < coalesce(r.precio, 0) then
    update reservas set medio_pago = null where id = r.id;
  end if;
end; $$;

-- El estado para la pantalla: jugadores con lo que les toca, lo que pagaron y lo que deben, y los
-- productos con entre quiénes van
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
        'n', x.parte, 'nombre', tp.nombre, 'cuenta_id', tp.cuenta_id,
        'cancha', x.cancha, 'cancha_pagado', x.cancha_pagado,
        'consumos', x.consumos, 'consumos_pagado', x.consumos_pagado,
        'debe', greatest(x.cancha - x.cancha_pagado, 0) + x.consumos_debe,
        'medios', (select coalesce(jsonb_agg(distinct m.medio), '[]'::jsonb) from (
                     select medio from turno_pagos where reserva_id = r.id and parte = x.parte
                     union select vp.medio from venta_pagos vp join ventas v on v.id = vp.venta_id where v.reserva_id = r.id and vp.parte = x.parte) m)
      ) order by x.parte), '[]'::jsonb)
      from public._partes_turno(p_reserva) x
      left join turno_partes tp on tp.reserva_id = r.id and tp.n = x.parte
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

revoke all on function public.dividir_turno(uuid, int), public.nombrar_parte(uuid, int, text, uuid), public.asignar_item_turno(uuid, int[]),
  public.deshacer_division(uuid), public.cobrar_parte_turno(uuid, int, jsonb), public.anular_pagos_parte(uuid, int),
  public.turno_dividido(uuid) from public, anon;
grant execute on function public.dividir_turno(uuid, int), public.nombrar_parte(uuid, int, text, uuid), public.asignar_item_turno(uuid, int[]),
  public.deshacer_division(uuid), public.cobrar_parte_turno(uuid, int, jsonb), public.anular_pagos_parte(uuid, int),
  public.turno_dividido(uuid) to authenticated;

-- ============================================================
-- 6. Libro de caja: cada pago de la cancha de un jugador; el turno "dividido" no se cuenta dos veces
-- ============================================================

create or replace function public._libro_turno_parte(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p turno_pagos%rowtype; r reservas%rowtype; v_dueno uuid; v_nombre text;
begin
  select * into p from turno_pagos where id = p_id;
  select * into r from reservas where id = p.reserva_id;
  select dueno_id into v_dueno from complejos where id = p.complejo_id;
  select nombre into v_nombre from turno_partes where reserva_id = p.reserva_id and n = p.parte;
  perform _libro_poner('turno_parte', p_id, p.id is not null and r.id is not null and r.estado = 'confirmada',
    v_dueno, p.complejo_id, 'ingreso', 'turnos', p.monto, p.medio,
    'Turno · ' || coalesce(r.nombre, 'sin nombre') || ' (' || coalesce(v_nombre, 'jugador ' || p.parte) || ')',
    r.fecha, p.cobrado_por, r.id::text,
    _caja_del_dia(p.complejo_id, p.cobrado_por, p.medio, p.created_at),
    'Se anuló el pago o se canceló el turno');
end; $$;

create or replace function public._libro_turno(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r reservas%rowtype; v_dueno uuid; v_cobrado boolean; v_p2 numeric; x record;
begin
  select * into r from reservas where id = p_id;
  select dueno_id into v_dueno from complejos where id = r.complejo_id;
  v_cobrado := r.id is not null and r.tipo in ('turno', 'clase') and r.estado = 'confirmada' and r.medio_pago is not null
               and r.medio_pago <> 'dividido' and r.precio is not null;
  v_p2 := case when r.medio_pago2 is not null then r.monto_pago2 else 0 end;
  perform _libro_poner('turno', p_id, v_cobrado and r.medio_pago <> 'bonificado',
    v_dueno, r.complejo_id, 'ingreso', case when r.tipo = 'clase' then 'clases' else 'turnos' end, r.precio - v_p2, r.medio_pago,
    case when r.tipo = 'clase' then 'Clase · ' else 'Turno · ' end || coalesce(r.nombre, 'sin nombre'),
    r.fecha, coalesce(r.cobrado_por, r.creada_por), r.id::text,
    _caja_del_dia(r.complejo_id, r.cobrado_por, r.medio_pago, coalesce(r.cobrado_at, r.created_at)),
    'El turno se canceló o se sacó el cobro');
  perform _libro_poner('turno2', p_id, v_cobrado and r.medio_pago2 is not null and r.medio_pago2 <> 'bonificado',
    v_dueno, r.complejo_id, 'ingreso', case when r.tipo = 'clase' then 'clases' else 'turnos' end, v_p2, r.medio_pago2,
    case when r.tipo = 'clase' then 'Clase · ' else 'Turno · ' end || coalesce(r.nombre, 'sin nombre') || ' (2.º medio)',
    r.fecha, coalesce(r.cobrado_por, r.creada_por), r.id::text,
    _caja_del_dia(r.complejo_id, r.cobrado_por, r.medio_pago2, coalesce(r.cobrado_at, r.created_at)),
    'El turno se canceló o se sacó el cobro');
  -- Los pagos de cada jugador siguen al turno (si se cancela, se anulan; si cambia la fecha, se mueven)
  for x in select id from turno_pagos where reserva_id = p_id loop
    perform _libro_turno_parte(x.id);
  end loop;
end; $$;

create or replace function public.libro_desde_origen() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_id uuid := case when tg_op = 'DELETE' then old.id else new.id end;
begin
  case tg_table_name
    when 'pagos_inscripcion' then perform _libro_inscripcion(v_id);
    when 'reservas' then perform _libro_turno(v_id);
    when 'turno_pagos' then perform _libro_turno_parte(v_id);
    when 'cuenta_pagos' then perform _libro_cuenta(v_id);
    when 'venta_pagos' then perform _libro_venta(v_id);
    when 'caja_movimientos_turno' then perform _libro_caja_dia(v_id);
    when 'cuotas_alumnos' then perform _libro_cuota(v_id);
    when 'pagos_profes' then perform _libro_pago_profe(v_id);
    when 'compras' then perform _libro_compra(v_id);
    when 'caja_movimientos' then perform _libro_caja_vieja(v_id);
  end case;
  return null;
end; $$;

drop trigger if exists libro_caja on public.turno_pagos;
create trigger libro_caja after insert or update or delete on public.turno_pagos
  for each row execute function public.libro_desde_origen();

-- El control del libro: el turno "dividido" no suma el precio; suman los pagos de cada jugador
create or replace function public.control_libro_caja()
returns table (dueno_id uuid, mes text, tipo text, caja_hoy bigint, libro bigint)
language sql stable security definer set search_path = public as $$
  with vieja as (
    select p.organizador_id d, _fecha_ar(p.created_at) f, 'ingreso' t, p.monto m from pagos_inscripcion p where p.medio <> 'bonificado'
    union all
    select c.dueno_id, r.fecha, 'ingreso',
           (case when r.medio_pago <> 'bonificado' then r.precio - coalesce(r.monto_pago2, 0) else 0 end)
           + (case when r.medio_pago2 is not null and r.medio_pago2 <> 'bonificado' then r.monto_pago2 else 0 end)
      from reservas r join complejos c on c.id = r.complejo_id
      where r.tipo in ('turno', 'clase') and r.estado = 'confirmada' and r.medio_pago is not null and r.medio_pago <> 'dividido' and r.precio is not null
    union all
    select c.dueno_id, r.fecha, 'ingreso', t.monto
      from turno_pagos t join reservas r on r.id = t.reserva_id join complejos c on c.id = t.complejo_id
      where r.estado = 'confirmada'
    union all
    select c.dueno_id, _fecha_ar(p.created_at), 'ingreso', p.monto from cuenta_pagos p join complejos c on c.id = p.complejo_id where p.medio <> 'bonificado'
    union all
    select c.dueno_id, _fecha_ar(p.created_at), 'ingreso', p.monto from venta_pagos p join ventas v on v.id = p.venta_id join complejos c on c.id = p.complejo_id
      where not v.anulada or v.devuelta
    union all
    select c.dueno_id, _fecha_ar(m.created_at), m.tipo, m.monto from caja_movimientos_turno m join complejos c on c.id = m.complejo_id
      where m.tipo in ('ingreso', 'gasto')
    union all
    select c.dueno_id, _fecha_ar(q.created_at), 'ingreso', q.monto from cuotas_alumnos q join complejos c on c.id = q.complejo_id where q.medio <> 'bonificado'
    union all
    select c.dueno_id, _fecha_ar(x.created_at), 'gasto', x.monto from pagos_profes x join complejos c on c.id = x.complejo_id
    union all
    select c.dueno_id, k.pagada_at, 'gasto', k.total from compras k join complejos c on c.id = k.complejo_id
      where not k.anulada and k.pagada_at is not null
    union all
    select m.organizador_id, m.fecha, m.tipo, m.monto from caja_movimientos m
  ), v as (
    select d, to_char(f, 'YYYY-MM') mes, t, round(sum(m) * 100)::bigint total from vieja where d is not null and m > 0 group by 1, 2, 3
  ), l as (
    select dueno_id d, to_char(fecha, 'YYYY-MM') mes, tipo t, sum(monto)::bigint total from movimientos
    where anulado_at is null and tipo in ('ingreso', 'gasto') and ref_tipo is not null and ref_tipo <> 'devolucion' group by 1, 2, 3
  )
  select coalesce(v.d, l.d), coalesce(v.mes, l.mes), coalesce(v.t, l.t), coalesce(v.total, 0), coalesce(l.total, 0)
  from v full join l on l.d = v.d and l.mes = v.mes and l.t = v.t
  order by 1, 2, 3;
$$;

-- Los cobros no en efectivo de una caja (para tildar al cerrar), también los de cada jugador
create or replace function public.cobros_para_confirmar(p_turno uuid)
returns table (id uuid, concepto text, medio text, monto bigint, cargado_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare t caja_turnos%rowtype; v_dueno uuid;
begin
  select * into t from caja_turnos where caja_turnos.id = p_turno;
  if not found or not (t.usuario = auth.uid() or public.es_dueno_complejo(t.complejo_id)) then raise exception 'no_autorizado'; end if;
  select dueno_id into v_dueno from complejos where complejos.id = t.complejo_id;
  return query
    select m.id, m.concepto, m.medio, m.monto, m.cargado_at from movimientos m
    where m.dueno_id = v_dueno and m.anulado_at is null and m.medio <> 'efectivo'
      and m.ref_tipo in ('inscripcion', 'turno', 'turno2', 'turno_parte', 'cuenta', 'venta', 'cuota_clase')
      and m.cargado_por = t.usuario and (m.complejo_id = t.complejo_id or m.ref_tipo = 'inscripcion')
      and m.cargado_at >= t.abierta_at and m.cargado_at <= coalesce(t.cerrada_at, now())
    order by m.cargado_at;
end; $$;
revoke all on function public.cobros_para_confirmar(uuid) from public, anon;
grant execute on function public.cobros_para_confirmar(uuid) to authenticated;

-- ============================================================
-- 7. Caja del día: los pagos de cada jugador entran como "turnos" de quien los cobró
-- ============================================================

create or replace function public._resumen_turno(p_turno uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  t caja_turnos%rowtype;
  v_dueno uuid;
  v_hasta timestamptz;
  v_por_medio jsonb;
  v_por_origen jsonb;
  v_efectivo numeric;
  v_bonificado numeric;
  v_ing numeric;
  v_ret numeric;
  v_gas numeric;
  v_dev numeric;
begin
  select * into t from caja_turnos where id = p_turno;
  v_hasta := coalesce(t.cerrada_at, now());
  select dueno_id into v_dueno from complejos where id = t.complejo_id;

  with todos (origen, medio, monto) as (
    select 'mostrador', p.medio, p.monto
      from venta_pagos p join ventas v on v.id = p.venta_id
     where v.complejo_id = t.complejo_id and coalesce(p.cobrado_por, v.vendido_por) = t.usuario and (not v.anulada or v.devuelta)
       and p.created_at >= t.abierta_at and p.created_at <= v_hasta
    union all
    select 'cuentas', p.medio, p.monto
      from cuenta_pagos p
     where p.complejo_id = t.complejo_id and p.cobrado_por = t.usuario
       and p.created_at >= t.abierta_at and p.created_at <= v_hasta
    union all
    select 'inscripciones', p.medio, p.monto
      from pagos_inscripcion p
     where p.organizador_id = v_dueno and p.cobrado_por = t.usuario
       and p.created_at >= t.abierta_at and p.created_at <= v_hasta
    union all
    select 'turnos', r.medio_pago, r.precio - coalesce(r.monto_pago2, 0)
      from reservas r
     where r.complejo_id = t.complejo_id and r.cobrado_por = t.usuario and r.estado = 'confirmada'
       and r.medio_pago <> 'dividido' and r.precio is not null and r.precio > 0
       and r.cobrado_at >= t.abierta_at and r.cobrado_at <= v_hasta
    union all
    select 'turnos', r.medio_pago2, r.monto_pago2
      from reservas r
     where r.complejo_id = t.complejo_id and r.cobrado_por = t.usuario and r.estado = 'confirmada'
       and r.medio_pago2 is not null and r.precio is not null and r.precio > 0
       and r.cobrado_at >= t.abierta_at and r.cobrado_at <= v_hasta
    union all
    select 'turnos', x.medio, x.monto
      from turno_pagos x join reservas r on r.id = x.reserva_id
     where x.complejo_id = t.complejo_id and x.cobrado_por = t.usuario and r.estado = 'confirmada'
       and x.created_at >= t.abierta_at and x.created_at <= v_hasta
    union all
    select 'clases', q.medio, q.monto
      from cuotas_alumnos q
     where q.complejo_id = t.complejo_id and q.cobrado_por = t.usuario
       and q.created_at >= t.abierta_at and q.created_at <= v_hasta
  ), cobros as (select * from todos where medio <> 'bonificado')
  select
    (select coalesce(jsonb_object_agg(medio, total), '{}'::jsonb) from (select medio, sum(monto) as total from cobros group by medio) a),
    (select coalesce(jsonb_object_agg(origen, total), '{}'::jsonb) from (select origen, sum(monto) as total from cobros group by origen) b),
    (select coalesce(sum(monto), 0) from cobros where medio = 'efectivo'),
    (select coalesce(sum(monto), 0) from todos where medio = 'bonificado')
  into v_por_medio, v_por_origen, v_efectivo, v_bonificado;

  select coalesce(sum(monto) filter (where tipo = 'ingreso'), 0),
         coalesce(sum(monto) filter (where tipo = 'retiro'), 0),
         coalesce(sum(monto) filter (where tipo = 'gasto'), 0)
    into v_ing, v_ret, v_gas
    from caja_movimientos_turno where turno_id = t.id;

  select coalesce(sum(monto), 0) / 100.0 into v_dev
    from movimientos where caja_turno_id = t.id and ref_tipo = 'devolucion' and anulado_at is null;

  return jsonb_build_object(
    'por_medio', v_por_medio, 'por_origen', v_por_origen,
    'fondo', t.fondo, 'efectivo_cobrado', v_efectivo, 'bonificado', v_bonificado,
    'ingresos', v_ing, 'retiros', v_ret, 'gastos', v_gas, 'devoluciones', v_dev,
    'efectivo_esperado', t.fondo + v_efectivo + v_ing - v_ret - v_gas - v_dev
  );
end;
$$;

-- ============================================================
-- Vuelta atrás (si hiciera falta; antes, deshacer las divisiones con pagos):
--   drop trigger if exists libro_caja on public.turno_pagos; drop trigger if exists exigir_caja_efectivo on public.turno_pagos;
--   drop trigger if exists venta_pago_turno_dividido on public.venta_pagos; drop trigger if exists reserva_division_protegida on public.reservas;
--   drop function if exists public.cobrar_parte_turno(uuid, int, jsonb), public.anular_pagos_parte(uuid, int), public.turno_dividido(uuid),
--     public.dividir_turno(uuid, int), public.nombrar_parte(uuid, int, text, uuid), public.asignar_item_turno(uuid, int[]),
--     public.deshacer_division(uuid), public._partes_turno(uuid), public._consumos_partes(uuid), public._division_con_pagos(uuid),
--     public._cuota(numeric, int, int), public._libro_turno_parte(uuid), public.reserva_division_protegida(), public.venta_pago_turno_dividido();
--   drop table if exists public.turno_pagos, public.turno_item_partes, public.turno_partes;
--   alter table public.venta_pagos drop column if exists parte; alter table public.reservas drop column if exists partes;
--   (y volver a correr de 20261054: _libro_turno, control_libro_caja, cobros_para_confirmar, _resumen_turno y el check de medio_pago;
--    de 20261045: libro_desde_origen)
-- ============================================================
