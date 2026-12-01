-- Pruebas de 20261059_productos_numero.sql. Correr SOLO en el proyecto de PRUEBA, después de la migración.
-- Todo se deshace al final (no queda nada guardado).
-- Resultado: una fila con la cantidad de casos, si todos dan bien y los que fallan.

begin;

create temp table resultados (n serial, caso text, ok boolean, detalle text) on commit drop;
grant all on resultados to authenticated;
grant usage on sequence resultados_n_seq to authenticated;

insert into complejos (id, dueno_id, reservas_habilitadas)
values ('cprueba-numero', (select id from organizers where username = 'organizador-prueba'), true);

insert into resultados (caso, ok)
select 'Todos los productos que ya había tienen número', not exists (select 1 from productos where numero is null);
insert into resultados (caso, ok)
select 'Ningún número se repite dentro de un complejo', not exists (select 1 from productos group by complejo_id, numero having count(*) > 1);

select set_config('request.jwt.claims', json_build_object('sub', (select id from organizers where username = 'organizador-prueba'), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare
  a uuid; b uuid; c uuid;
begin
  insert into productos (complejo_id, nombre, precio) values ('cprueba-numero', 'Agua', 1500) returning id into a;
  insert into productos (complejo_id, nombre, precio, numero) values ('cprueba-numero', 'Gaseosa', 2000, 99) returning id into b;
  insert into resultados (caso, ok) values ('El primero del complejo es el 1', (select numero from productos where id = a) = 1);
  insert into resultados (caso, ok) values ('El segundo es el 2 aunque se mande otro número', (select numero from productos where id = b) = 2);
  update productos set numero = 50, nombre = 'Agua 500' where id = a;
  insert into resultados (caso, ok) values ('No se puede cambiar el número (el resto del cambio sí)', (select numero = 1 and nombre = 'Agua 500' from productos where id = a));
  delete from productos where id = b;
  insert into productos (complejo_id, nombre, precio) values ('cprueba-numero', 'Grip', 3000) returning id into c;
  insert into resultados (caso, ok) values ('Después de borrar el último sigue el máximo + 1 (2)', (select numero from productos where id = c) = 2);
end $$;

reset role;
select count(*) as casos, bool_and(ok) as todo_ok, string_agg(caso || ': ' || coalesce(detalle, ''), ' / ') filter (where not ok) as fallan from resultados;
rollback;
