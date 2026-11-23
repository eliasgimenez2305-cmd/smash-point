-- Planes por cuenta (23/11/2026)
--
-- En la Caja de la plataforma el cliente pasa a ser la CUENTA (el organizador que entra a la app), no
-- el complejo. El plan de la cuenta vale para todos sus complejos:
-- - plan_bloqueado('complejo', id): también si la cuenta dueña del complejo está vencida o suspendida.
-- - plan_tope_empleados(): el tope sale del plan del complejo o, si no tiene, del de su dueño.
-- - mi_plan(): el empleado también ve el plan de la cuenta dueña de su complejo (para los carteles).
-- Los clientes viejos de tipo "complejo" siguen funcionando igual hasta que se editen (ahí pasan a cuenta).
--
-- Prueba: supabase/pruebas/planes_por_cuenta.sql (solo en el proyecto de PRUEBA). Vuelta atrás: al final.

create or replace function public.plan_bloqueado(p_tipo text, p_ref text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select p_ref is not null and not public.es_creador() and exists (
    select 1 from plataforma_clientes c
    where c.activo and public.plan_estado(c) in ('vencido', 'suspendido') and (
      (c.tipo = p_tipo and c.ref_id = p_ref)
      or (p_tipo = 'complejo' and c.tipo = 'organizador'
          and c.ref_id = (select x.dueno_id::text from complejos x where x.id = p_ref))
    )
  );
$$;
revoke all on function public.plan_bloqueado(text, text) from public;
grant execute on function public.plan_bloqueado(text, text) to anon, authenticated;

create or replace function public.plan_tope_empleados()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tope int;
  v_hay boolean := false;
begin
  if public.es_creador() then return new; end if;
  -- Primero el plan propio del complejo (clientes viejos); si no, el de la cuenta dueña
  select true, p.empleados into v_hay, v_tope
  from plataforma_clientes c join plataforma_planes p on p.id = c.plan_id
  where c.tipo = 'complejo' and c.ref_id = new.complejo_id and c.activo
  limit 1;
  if not coalesce(v_hay, false) then
    select p.empleados into v_tope
    from plataforma_clientes c join plataforma_planes p on p.id = c.plan_id
    where c.tipo = 'organizador' and c.activo
      and c.ref_id = (select x.dueno_id::text from complejos x where x.id = new.complejo_id)
    limit 1;
  end if;
  if v_tope is not null and (select count(*) from colaboradores where complejo_id = new.complejo_id) >= v_tope then
    raise exception 'tope_empleados';
  end if;
  return new;
end;
$$;

drop function if exists public.mi_plan();
create function public.mi_plan()
returns table (tipo text, ref_id text, nombre text, estado text, fin date, dias_gracia int, modo text, plan_nombre text,
               modulo_torneos boolean, modulo_reservas boolean, modulo_cantina boolean, reportes boolean, empleados int,
               creditos_torneo int, creditos_corto int, torneos_pagados text[])
language sql
stable
security definer
set search_path = public
as $$
  select c.tipo, c.ref_id, c.nombre, public.plan_estado(c), public.plan_fin(c), c.dias_gracia, c.modo, p.nombre,
         p.modulo_torneos, p.modulo_reservas, p.modulo_cantina, p.reportes, p.empleados,
         (select count(*)::int from plataforma_creditos k where k.cliente_id = c.id and k.torneo_id is null and k.tipo = 'torneo'),
         (select count(*)::int from plataforma_creditos k where k.cliente_id = c.id and k.torneo_id is null and k.tipo = 'corto'),
         coalesce((select array_agg(k.torneo_id) from plataforma_creditos k where k.cliente_id = c.id and k.torneo_id is not null), '{}')
  from plataforma_clientes c
  left join plataforma_planes p on p.id = c.plan_id
  where c.activo and auth.uid() is not null and (
    (c.tipo = 'organizador' and c.ref_id = auth.uid()::text)
    or (c.tipo = 'organizador' and c.ref_id in (
      select x.dueno_id::text from complejos x where x.id in (select m.complejo_id from public.mis_complejos_colaborador() m)))
    or (c.tipo = 'complejo' and (
      c.ref_id in (select x.id from complejos x where x.dueno_id = auth.uid())
      or c.ref_id in (select m.complejo_id from public.mis_complejos_colaborador() m)
    ))
  );
$$;
revoke all on function public.mi_plan() from public, anon;
grant execute on function public.mi_plan() to authenticated;

select 'FIN_MIGRACION_20261057' as fin;

-- ============================================================
-- Vuelta atrás: volver a correr las definiciones de 20261034_planes_en_la_app.sql (plan_bloqueado,
-- plan_tope_empleados) y de 20261036_creditos.sql (mi_plan).
-- ============================================================
