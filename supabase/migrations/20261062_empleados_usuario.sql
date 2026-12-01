-- Empleados con usuario y contraseña que les pone el dueño del complejo.
--
-- Hasta ahora el empleado tenía que crearse su propia cuenta (teléfono + código, o mail), y todo eso
-- dependía de la función "Cuentas". Ahora el dueño también puede darlo de alta con un usuario (ej:
-- "caja1") y una contraseña, desde Perfil y empleados. La cuenta la crea la Edge Function
-- "empleados" (supabase/functions/empleados) con un mail interno que nunca recibe correos, ya
-- confirmada. El dueño puede cambiarle la contraseña o darlo de baja; la contraseña no se puede ver.
--
-- - colaboradores.usuario (único en toda la app) y colaboradores.auth_id (la cuenta creada).
-- - usuario y auth_id solo los pone la función (con la clave de servicio): ni el dueño ni nadie
--   desde la app los puede cargar o cambiar.
-- - Los empleados con usuario NO dependen de la función "Cuentas" (que es para los jugadores):
--   se cargan, entran y tienen sus permisos aunque esté apagada. Los de teléfono o mail siguen
--   como antes (solo con Cuentas prendida).
-- - El tope de empleados del plan vale igual para los dos tipos.
--
-- Prueba: supabase/pruebas/empleados_usuario.sql (solo en el proyecto de PRUEBA). Vuelta atrás: al final.

alter table public.colaboradores add column if not exists usuario text
  check (usuario is null or usuario ~ '^[a-z0-9][a-z0-9._-]{2,29}$');
alter table public.colaboradores add column if not exists auth_id uuid references auth.users(id) on delete cascade;
create unique index if not exists colaboradores_usuario on public.colaboradores (usuario) where usuario is not null;
create unique index if not exists colaboradores_auth on public.colaboradores (auth_id) where auth_id is not null;

alter table public.colaboradores drop constraint if exists colaboradores_mail_o_telefono;
alter table public.colaboradores add constraint colaboradores_mail_o_telefono
  check (email is not null or telefono is not null or auth_id is not null);
alter table public.colaboradores drop constraint if exists colaboradores_usuario_completo;
alter table public.colaboradores add constraint colaboradores_usuario_completo
  check ((usuario is null) = (auth_id is null));

-- usuario y auth_id: solo desde la Edge Function (clave de servicio, sin usuario logueado)
create or replace function public._colaborador_usuario_protegido()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is not null and (
       (tg_op = 'INSERT' and (new.usuario is not null or new.auth_id is not null))
    or (tg_op = 'UPDATE' and (new.usuario is distinct from old.usuario or new.auth_id is distinct from old.auth_id))
  ) then
    raise exception 'usuario_solo_por_funcion';
  end if;
  return new;
end;
$$;
drop trigger if exists colaborador_usuario_protegido on public.colaboradores;
create trigger colaborador_usuario_protegido before insert or update on public.colaboradores
  for each row execute function public._colaborador_usuario_protegido();

-- Con "Cuentas" apagada no se cargan empleados nuevos... salvo los de usuario
drop trigger if exists funcion_cuentas on public.colaboradores;
create trigger funcion_cuentas before insert on public.colaboradores
  for each row when (new.auth_id is null) execute function public.funcion_requerida('cuentas');

-- ============================================================
-- Quién es empleado: por su cuenta de usuario (siempre) o por mail/teléfono confirmados (solo con
-- Cuentas prendida, como antes)
-- ============================================================

create or replace function public.colaborador_permiso(p_complejo text, p_permiso text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from colaboradores c
    join complejos x on x.id = c.complejo_id and x.reservas_habilitadas
    join auth.users u on u.id = auth.uid()
      and (c.auth_id = u.id
        or (public.funcion_activa('cuentas')
            and ((u.email_confirmed_at is not null and lower(u.email) = c.email)
              or (u.phone_confirmed_at is not null and u.phone = c.telefono))))
    where c.complejo_id = p_complejo
      and case p_permiso
            when 'agenda' then c.p_agenda
            when 'canchas' then c.p_canchas
            when 'resultados' then c.p_resultados or c.p_torneos
            when 'torneos' then c.p_torneos
            when 'consumos' then c.p_consumos
            else false
          end
  );
$$;

create or replace function public.mis_complejos_colaborador()
returns table (complejo_id text, dueno_id uuid, p_agenda boolean, p_resultados boolean, p_torneos boolean, p_canchas boolean, p_consumos boolean)
language sql
stable
security definer
set search_path = public
as $$
  select c.complejo_id, x.dueno_id, c.p_agenda, c.p_resultados, c.p_torneos, c.p_canchas, c.p_consumos
  from colaboradores c
  join complejos x on x.id = c.complejo_id and x.reservas_habilitadas
  join auth.users u on u.id = auth.uid()
    and (c.auth_id = u.id
      or (public.funcion_activa('cuentas')
          and ((u.email_confirmed_at is not null and lower(u.email) = c.email)
            or (u.phone_confirmed_at is not null and u.phone = c.telefono))));
$$;

-- Avisos de la campanita (20261042_avisos.sql): también a los empleados con usuario
create or replace function public._empleados_con(p_complejo text, p_permiso text)
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select u.id
    from colaboradores c
    join auth.users u on u.id = c.auth_id
                      or (public.funcion_activa('cuentas')
                          and ((u.email_confirmed_at is not null and lower(u.email) = c.email)
                            or (u.phone_confirmed_at is not null and u.phone = c.telefono)))
   where c.complejo_id = p_complejo
     and case p_permiso when 'agenda' then c.p_agenda when 'torneos' then c.p_torneos else false end;
$$;
revoke all on function public._empleados_con(text, text) from public, anon, authenticated;

-- Al cambiarle la contraseña a un empleado con usuario se cierran sus sesiones abiertas (la usa solo
-- la Edge Function, con la clave de servicio). El acceso que ya tenga vence solo en menos de 1 hora.
create or replace function public.cerrar_sesiones_empleado(p_auth uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from colaboradores where auth_id = p_auth) then
    raise exception 'no_es_empleado';
  end if;
  delete from auth.refresh_tokens where user_id = p_auth::text;
  delete from auth.sessions where user_id = p_auth;
end;
$$;
revoke all on function public.cerrar_sesiones_empleado(uuid) from public, anon, authenticated;
grant execute on function public.cerrar_sesiones_empleado(uuid) to service_role;

select 'FIN_MIGRACION_20261062' as fin;

-- ============================================================
-- Vuelta atrás (a mano, en este orden): volver a correr las definiciones de colaborador_permiso y
-- mis_complejos_colaborador de 20261041_telefonos_empleados.sql y _empleados_con de
-- 20261042_avisos.sql; después:
-- drop function if exists public.cerrar_sesiones_empleado(uuid);
-- drop trigger if exists colaborador_usuario_protegido on public.colaboradores;
-- drop function if exists public._colaborador_usuario_protegido();
-- drop trigger if exists funcion_cuentas on public.colaboradores;
-- create trigger funcion_cuentas before insert on public.colaboradores for each row execute function public.funcion_requerida('cuentas');
-- (borrar antes las cuentas de los empleados con usuario desde la app, "Quitar")
-- alter table public.colaboradores drop constraint if exists colaboradores_usuario_completo;
-- alter table public.colaboradores drop constraint if exists colaboradores_mail_o_telefono;
-- alter table public.colaboradores add constraint colaboradores_mail_o_telefono check (email is not null or telefono is not null);
-- alter table public.colaboradores drop column if exists auth_id;
-- alter table public.colaboradores drop column if exists usuario;
