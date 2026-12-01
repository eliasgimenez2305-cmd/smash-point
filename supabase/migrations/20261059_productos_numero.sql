-- Número interno de cada producto (27/11/2026): 1, 2, 3… por complejo, lo pone la base sola.
--
-- - Los productos que ya existen se numeran por orden de carga (created_at).
-- - Cada producto nuevo recibe el máximo de su complejo + 1. Un hueco del medio no se rellena (si se
--   borra el 5 de 10, el próximo es el 11); solo si se borra el último, su número vuelve a usarse.
-- - No se puede cambiar (el trigger de update deja el que tenía).
-- - Es aparte del código de barras (productos.codigo, 20261030).
--
-- Se corre una vez en Supabase > SQL Editor (primero en el proyecto de PRUEBA), después de 20261058.
-- Prueba: supabase/pruebas/productos_numero.sql. Vuelta atrás: al final.

alter table public.productos add column if not exists numero int;

-- Los que ya existen, por orden de carga dentro de cada complejo
with orden as (
  select id, row_number() over (partition by complejo_id order by created_at, id) as n
  from public.productos
  where numero is null
)
update public.productos p set numero = o.n
from orden o
where p.id = o.id;

alter table public.productos alter column numero set not null;
create unique index if not exists productos_un_numero on public.productos (complejo_id, numero);

create or replace function public._producto_numero()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    -- Un candado por complejo para que dos productos cargados a la vez no tomen el mismo número
    perform pg_advisory_xact_lock(hashtext('producto_numero:' || new.complejo_id));
    select coalesce(max(numero), 0) + 1 into new.numero from productos where complejo_id = new.complejo_id;
  else
    new.numero := old.numero;
  end if;
  return new;
end;
$$;
revoke all on function public._producto_numero() from public, anon, authenticated;

drop trigger if exists producto_numero on public.productos;
create trigger producto_numero
  before insert or update of numero on public.productos
  for each row execute function public._producto_numero();

-- Vuelta atrás:
--   drop trigger if exists producto_numero on public.productos;
--   drop function if exists public._producto_numero();
--   drop index if exists public.productos_un_numero;
--   alter table public.productos drop column if exists numero;
