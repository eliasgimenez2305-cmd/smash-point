-- Avisos para el creador (23/11/2026). Usan la misma bandeja (notificaciones) que la campanita, así que
-- también llegan al celular si el creador los activó (push_aviso, 20261043).
--
-- - torneo_nuevo: un organizador crea un torneo (no los "solo información" ni los del creador).
-- - cuenta_sin_plan: una cuenta que no está en Clientes crea un torneo o usa Reservas/Cantina (una vez).
-- - plan_por_vencer (7 y 3 días antes), plan_en_gracia (el día después de vencer), plan_vencido (se
--   terminó la gracia: queda en solo lectura).
-- - cuotas_mes (día 1: cuánto entra) y cuotas_faltan (día 15: quién no pagó).
-- - publicidad_termina (5 días antes de su fecha "hasta").
-- Cada creador elige cuáles recibe (avisos_apagados). La revisión diaria corre a las 9 (hora argentina).
--
-- Prueba: supabase/pruebas/avisos_creador.sql (solo en el proyecto de PRUEBA). Vuelta atrás: al final.

create table if not exists public.avisos_apagados (
  usuario_id uuid not null references auth.users(id) on delete cascade,
  tipo text not null,
  primary key (usuario_id, tipo)
);
alter table public.avisos_apagados enable row level security;
revoke all on public.avisos_apagados from public, anon, authenticated;
grant select, insert, delete on public.avisos_apagados to authenticated;
drop policy if exists "Cada uno elige sus avisos" on public.avisos_apagados;
create policy "Cada uno elige sus avisos" on public.avisos_apagados for all to authenticated
  using (usuario_id = auth.uid()) with check (usuario_id = auth.uid());

-- Anota un aviso para todos los creadores que no lo apagaron
create or replace function public._avisar_creadores(p_tipo text, p_titulo text, p_texto text, p_destino jsonb, p_ref text)
returns void
language sql
security definer
set search_path = public
as $$
  select public._avisar(
    array(select o.id from organizers o where o.role = 'creador'
            and not exists (select 1 from avisos_apagados a where a.usuario_id = o.id and a.tipo = p_tipo)),
    p_tipo, p_titulo, p_texto, p_destino, p_ref);
$$;
revoke all on function public._avisar_creadores(text, text, text, jsonb, text) from public, anon, authenticated;

-- 50000 → "$50.000"
create or replace function public._pesos(p numeric)
returns text
language sql
immutable
as $$
  select '$' || replace(to_char(round(p), 'FM999,999,999,999'), ',', '.');
$$;

-- Nombre del mes en castellano
create or replace function public._nombre_mes(p date)
returns text
language sql
immutable
as $$
  select (array['enero','febrero','marzo','abril','mayo','junio','julio','agosto','septiembre','octubre','noviembre','diciembre'])[extract(month from p)::int];
$$;

-- El cliente de la plataforma de una cuenta (por la cuenta o, en los viejos, por su complejo)
create or replace function public._cliente_de_cuenta(p_cuenta uuid)
returns public.plataforma_clientes
language sql
stable
security definer
set search_path = public
as $$
  select c.* from plataforma_clientes c
   where c.activo and (
     (c.tipo = 'organizador' and c.ref_id = p_cuenta::text)
     or (c.tipo = 'complejo' and c.ref_id in (select x.id from complejos x where x.dueno_id = p_cuenta)))
   order by (c.tipo = 'organizador') desc
   limit 1;
$$;
revoke all on function public._cliente_de_cuenta(uuid) from public, anon, authenticated;

-- "Plan Torneos, al día." / "No está en Clientes." para el texto del aviso
create or replace function public._estado_plan_texto(c public.plataforma_clientes)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case when c.id is null then 'No está en Clientes.'
    else coalesce('Plan ' || (select p.nombre from plataforma_planes p where p.id = c.plan_id) || ', ', 'Sin plan, ')
         || case public.plan_estado(c) when 'al_dia' then 'al día' when 'por_vencer' then 'por vencer' when 'en_gracia' then 'en gracia'
              when 'vencido' then 'vencido' when 'suspendido' then 'suspendido' when 'bonificado' then 'gratis' when 'prueba' then 'en prueba'
              when 'por_torneo' then 'paga por torneo' else public.plan_estado(c) end || '.'
  end;
$$;
revoke all on function public._estado_plan_texto(public.plataforma_clientes) from public, anon, authenticated;

-- ============================================================
-- Torneo nuevo
-- ============================================================
create or replace function public.avisos_torneo_creador()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_org organizers%rowtype;
  v_cli plataforma_clientes%rowtype;
  v_fecha text;
begin
  begin
    if new.organizador_id is null or coalesce((new.datos->>'infoOnly')::boolean, false) then return new; end if;
    select * into v_org from organizers where id = new.organizador_id;
    if not found or v_org.role = 'creador' then return new; end if;
    v_cli := public._cliente_de_cuenta(new.organizador_id);
    v_fecha := case when new.datos->>'date' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}' then left(new.datos->>'date', 10) end;
    perform public._avisar_creadores('torneo_nuevo', 'Torneo nuevo',
      v_org.name || ' creó ' || coalesce(nullif(new.datos->>'name', ''), 'un torneo')
        || coalesce(' (' || to_char(v_fecha::date, 'DD/MM') || ')', '') || '. ' || public._estado_plan_texto(v_cli),
      jsonb_build_object('ir', 'creador-torneos', 'torneo', new.id), new.id);
    if v_cli.id is null then
      perform public._avisar_creadores('cuenta_sin_plan', 'Cuenta sin plan',
        v_org.name || ' empezó a usar la app (creó un torneo) y no está en Clientes.',
        jsonb_build_object('ir', 'creador-caja', 'vista', 'clientes'), new.organizador_id::text);
    end if;
  exception when others then
    raise warning 'aviso al creador no anotado: %', sqlerrm;
  end;
  return new;
end;
$$;
drop trigger if exists avisos_torneo_creador on public.torneos;
create trigger avisos_torneo_creador after insert on public.torneos
  for each row execute function public.avisos_torneo_creador();

-- ============================================================
-- Revisión diaria (planes, cuotas, publicidades, cuentas sin plan)
-- ============================================================
create or replace function public.avisar_creador_diario()
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  hoy date := (now() at time zone 'America/Argentina/Buenos_Aires')::date;
  mes text := to_char((now() at time zone 'America/Argentina/Buenos_Aires')::date, 'YYYY-MM');
  r record;
  n int := 0;
  v_total numeric;
  v_cant int;
  v_nombres text;
begin
  -- Planes: por vencer (7 y 3 días antes), en gracia (el día después) y vencido (terminó la gracia)
  for r in
    select c.*, public.plan_fin(c) as fin from plataforma_clientes c
     where c.activo and not c.suspendido and c.modo <> 'por_torneo'
  loop
    continue when r.fin is null;
    if r.fin - hoy in (7, 3) then
      perform public._avisar_creadores('plan_por_vencer', 'Plan por vencer',
        r.nombre || ' vence en ' || (r.fin - hoy) || ' días (' || to_char(r.fin, 'DD/MM') || ')' || coalesce('. Cuota ' || public._pesos(r.cuota_mensual), '') || '.',
        jsonb_build_object('ir', 'creador-caja', 'vista', 'clientes'), r.id || '|' || r.fin || '|' || (r.fin - hoy));
      n := n + 1;
    elsif hoy = r.fin + 1 then
      perform public._avisar_creadores('plan_en_gracia', 'En gracia',
        r.nombre || ' venció el ' || to_char(r.fin, 'DD/MM') || ': tiene ' || r.dias_gracia || ' días de gracia antes de quedar en solo lectura.',
        jsonb_build_object('ir', 'creador-caja', 'vista', 'clientes'), r.id || '|' || r.fin);
      n := n + 1;
    elsif hoy = r.fin + r.dias_gracia + 1 then
      perform public._avisar_creadores('plan_vencido', 'Plan vencido',
        r.nombre || ' quedó en solo lectura: venció el ' || to_char(r.fin, 'DD/MM') || ' y terminó la gracia.',
        jsonb_build_object('ir', 'creador-caja', 'vista', 'clientes'), r.id || '|' || r.fin);
      n := n + 1;
    end if;
  end loop;

  -- Cuotas del mes: el día 1, cuánto entra; el 15, quién no pagó
  if extract(day from hoy) = 1 then
    select coalesce(sum(c.cuota_mensual), 0), count(*) into v_total, v_cant
      from plataforma_clientes c where c.activo and c.cuota_mensual is not null and c.desde <= mes and c.modo <> 'por_torneo';
    if v_cant > 0 then
      perform public._avisar_creadores('cuotas_mes', 'Cuotas de ' || public._nombre_mes(hoy),
        'Este mes entran ' || public._pesos(v_total) || ' de ' || v_cant || ' cliente' || case when v_cant = 1 then '' else 's' end || '. El 15 te aviso quién no pagó.',
        jsonb_build_object('ir', 'creador-caja', 'vista', 'mes'), mes);
      n := n + 1;
    end if;
  elsif extract(day from hoy) = 15 then
    select coalesce(sum(d.debe), 0), count(*), string_agg(d.nombre, ', ' order by d.nombre) into v_total, v_cant, v_nombres
      from (
        select c.nombre, c.cuota_mensual - coalesce((select sum(m.monto) from plataforma_movimientos m
                                                     where m.cliente_id = c.id and m.tipo = 'ingreso' and m.periodo = mes), 0) as debe
          from plataforma_clientes c
         where c.activo and c.cuota_mensual is not null and c.desde <= mes and c.modo <> 'por_torneo'
      ) d where d.debe > 0;
    if v_cant > 0 then
      perform public._avisar_creadores('cuotas_faltan', 'Faltan cobrar',
        v_cant || ' cliente' || case when v_cant = 1 then ' no pagó' else 's no pagaron' end || ' ' || public._nombre_mes(hoy) || ': '
          || public._pesos(v_total) || ' (' || v_nombres || ').',
        jsonb_build_object('ir', 'creador-caja', 'vista', 'mes'), mes);
      n := n + 1;
    end if;
  end if;

  -- Publicidades que terminan en 5 días
  for r in
    select v->>'id' as id, coalesce(v->>'name', 'un anuncio') as nombre, left(v->>'hasta', 10) as hasta
      from app_data a, jsonb_array_elements(a.value) v
     where a.key = 'sp:ads' and coalesce((v->>'active')::boolean, true) and v->>'hasta' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}'
  loop
    if r.hasta::date - hoy = 5 then
      perform public._avisar_creadores('publicidad_termina', 'Publicidad por terminar',
        'El anuncio de ' || r.nombre || ' termina en 5 días (' || to_char(r.hasta::date, 'DD/MM') || ').',
        jsonb_build_object('ir', 'creador-publicidad'), r.id || '|' || r.hasta);
      n := n + 1;
    end if;
  end loop;

  -- Cuentas que usan Reservas o Cantina (último día) y no están en Clientes
  for r in
    select distinct x.dueno_id, o.name from complejos x join organizers o on o.id = x.dueno_id
     where o.role <> 'creador' and (public._cliente_de_cuenta(x.dueno_id)).id is null
       and (exists (select 1 from ventas v where v.complejo_id = x.id and v.created_at > now() - interval '1 day')
         or exists (select 1 from reservas s where s.complejo_id = x.id and s.created_at > now() - interval '1 day'))
  loop
    perform public._avisar_creadores('cuenta_sin_plan', 'Cuenta sin plan',
      r.name || ' empezó a usar Reservas o Cantina y no está en Clientes.',
      jsonb_build_object('ir', 'creador-caja', 'vista', 'clientes'), r.dueno_id::text);
    n := n + 1;
  end loop;
  return n;
end;
$$;
revoke all on function public.avisar_creador_diario() from public, anon, authenticated;

-- Todos los días a las 9 de Argentina (12 UTC)
create extension if not exists pg_cron;
select cron.schedule('klubik-avisos-creador', '0 12 * * *', 'select public.avisar_creador_diario()');

select 'FIN_MIGRACION_20261058' as fin;

-- ============================================================
-- Vuelta atrás
-- ============================================================
--   select cron.unschedule('klubik-avisos-creador');
--   drop trigger if exists avisos_torneo_creador on public.torneos;
--   drop function if exists public.avisar_creador_diario(), public.avisos_torneo_creador(),
--     public._estado_plan_texto(public.plataforma_clientes), public._cliente_de_cuenta(uuid),
--     public._avisar_creadores(text, text, text, jsonb, text), public._pesos(numeric), public._nombre_mes(date);
--   drop table if exists public.avisos_apagados;
