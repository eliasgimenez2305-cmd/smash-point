-- Extracto de la cuenta y tope de fiado (23/11/2026)
--
-- - complejos.tope_fiado: tope general del complejo para todas las cuentas (null = sin tope). Lo
--   cambia solo el dueño con poner_tope_fiado().
-- - cuentas.tope: tope propio de esa cuenta (null = usa el general). Solo lo cambia el dueño (un
--   disparador frena al empleado aunque pueda corregir el nombre o el WhatsApp).
-- - El tope solo AVISA: el Mostrador muestra el cartel y deja "Cargar igual". La base no frena.
-- - cuentas_con_saldo() suma la columna tope (la propia de la cuenta).
-- - extracto_cuenta(): todos los movimientos de una cuenta en orden (consumos con su número de
--   venta, pagos, inscripciones vinculadas y sus pagos), para armar Debe / Haber / Saldo.
--
-- Prueba: supabase/pruebas/extracto_y_tope.sql (solo en el proyecto de PRUEBA). Vuelta atrás: al final.

-- ============================================================
-- 1. Columnas
-- ============================================================
alter table public.complejos add column if not exists tope_fiado numeric(12, 2);
alter table public.complejos drop constraint if exists complejos_tope_fiado_check;
alter table public.complejos add constraint complejos_tope_fiado_check check (tope_fiado is null or (tope_fiado > 0 and tope_fiado < 100000000));

alter table public.cuentas add column if not exists tope numeric(12, 2);
alter table public.cuentas drop constraint if exists cuentas_tope_check;
alter table public.cuentas add constraint cuentas_tope_check check (tope is null or (tope >= 0 and tope < 100000000));

-- ============================================================
-- 2. Solo el dueño pone o cambia el tope de una cuenta
-- ============================================================
create or replace function public._tope_cuenta_solo_dueno()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if (tg_op = 'INSERT' and new.tope is not null) or (tg_op = 'UPDATE' and new.tope is distinct from old.tope) then
    if auth.uid() is not null and not public.es_dueno_complejo(new.complejo_id) then
      raise exception 'solo_dueno';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public._tope_cuenta_solo_dueno() from public, anon, authenticated;

drop trigger if exists tope_cuenta_solo_dueno on public.cuentas;
create trigger tope_cuenta_solo_dueno before insert or update on public.cuentas
  for each row execute function public._tope_cuenta_solo_dueno();

-- Tope general del complejo (null = sin tope)
create or replace function public.poner_tope_fiado(p_complejo text, p_tope numeric)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.es_dueno_complejo(p_complejo) then
    raise exception 'no_autorizado';
  end if;
  if p_tope is not null and (p_tope <= 0 or p_tope >= 100000000) then
    raise exception 'datos_invalidos';
  end if;
  update complejos set tope_fiado = p_tope where id = p_complejo;
end;
$$;
revoke all on function public.poner_tope_fiado(text, numeric) from public, anon;
grant execute on function public.poner_tope_fiado(text, numeric) to authenticated;

-- ============================================================
-- 3. cuentas_con_saldo con el tope de la cuenta
-- ============================================================
drop function if exists public.cuentas_con_saldo(text);
create function public.cuentas_con_saldo(p_complejo text)
returns table (id uuid, nombre text, telefono text, nota text, consumido numeric, pagado numeric, ultimo timestamptz, debe_inscripciones numeric, tope numeric)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.puede_consumos(p_complejo) then
    raise exception 'no_autorizado';
  end if;
  return query
    select c.id, c.nombre, c.telefono, c.nota,
           coalesce((select sum(k.cantidad * k.precio_unitario) from cuenta_consumos k where k.cuenta_id = c.id), 0),
           coalesce((select sum(p.monto) from cuenta_pagos p where p.cuenta_id = c.id), 0),
           greatest(c.created_at,
                    (select max(k.created_at) from cuenta_consumos k where k.cuenta_id = c.id),
                    (select max(p.created_at) from cuenta_pagos p where p.cuenta_id = c.id)),
           coalesce((select sum(i.debe) from public._inscripciones_de_cuenta(c.id) i), 0),
           c.tope
    from cuentas c
    where c.complejo_id = p_complejo;
end;
$$;
revoke all on function public.cuentas_con_saldo(text) from public, anon;
grant execute on function public.cuentas_con_saldo(text) to authenticated;

-- ============================================================
-- 4. Extracto de la cuenta
-- ============================================================
-- tipo: consumo | pago | inscripcion | pago_inscripcion. debe/haber en pesos (uno de los dos en 0).
-- venta_id/venta_numero: la venta del Mostrador de ese consumo (si la hay y no está anulada).
-- La inscripción entra con su precio en la fecha en que se vinculó a la cuenta (o la de su primer
-- pago, si fue antes); las que no tienen precio no entran (tampoco sus pagos).
create or replace function public.extracto_cuenta(p_cuenta uuid)
returns table (id uuid, tipo text, fecha timestamptz, descripcion text, cantidad int, debe numeric, haber numeric,
               medio text, por_email text, venta_id uuid, venta_numero bigint)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from cuentas c where c.id = p_cuenta and public.puede_consumos(c.complejo_id)) then
    raise exception 'no_autorizado';
  end if;
  return query
    select k.id, 'consumo'::text, k.created_at, k.descripcion, k.cantidad, (k.cantidad * k.precio_unitario)::numeric, 0::numeric,
           null::text, k.cargado_por_email, v.id, v.numero
    from cuenta_consumos k
    left join lateral (select x.id, x.numero from ventas x where x.consumo_id = k.id and not x.anulada limit 1) v on true
    where k.cuenta_id = p_cuenta
    union all
    select p.id, 'pago', p.created_at, null, null, 0, p.monto, p.medio, p.cobrado_por_email, null, null
    from cuenta_pagos p
    where p.cuenta_id = p_cuenta
    union all
    select null, 'inscripcion',
           least(l.created_at, (select min(pi.created_at) from pagos_inscripcion pi
                                where pi.torneo_id = l.torneo_id and pi.categoria_id = l.categoria_id and pi.pareja_id = l.pareja_id and pi.jugador = l.jugador)),
           'Inscripción · ' || i.torneo || ' · ' || i.categoria || ' · ' || i.nombre, null, i.precio, 0, null, null, null, null
    from public._inscripciones_de_cuenta(p_cuenta) i
    join cuenta_jugadores l on l.torneo_id = i.torneo_id and l.categoria_id = i.categoria_id and l.pareja_id = i.pareja_id and l.jugador = i.jugador
    where i.precio is not null
    union all
    select pi.id, 'pago_inscripcion', pi.created_at, 'Pago inscripción · ' || i.torneo, null, 0, pi.monto, pi.medio, pi.cobrado_por_email, null, null
    from public._inscripciones_de_cuenta(p_cuenta) i
    join pagos_inscripcion pi on pi.torneo_id = i.torneo_id and pi.categoria_id = i.categoria_id and pi.pareja_id = i.pareja_id and pi.jugador = i.jugador
    where i.precio is not null;
end;
$$;
revoke all on function public.extracto_cuenta(uuid) from public, anon;
grant execute on function public.extracto_cuenta(uuid) to authenticated;

-- ============================================================
-- Vuelta atrás (no correr salvo que haya que deshacerla)
-- ============================================================
-- drop function if exists public.extracto_cuenta(uuid);
-- drop function if exists public.poner_tope_fiado(text, numeric);
-- drop trigger if exists tope_cuenta_solo_dueno on public.cuentas;
-- drop function if exists public._tope_cuenta_solo_dueno();
-- (y volver a crear cuentas_con_saldo como en 20261022_cobrar_todo.sql)
-- alter table public.cuentas drop column if exists tope;
-- alter table public.complejos drop column if exists tope_fiado;
