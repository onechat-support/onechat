-- ONEchat · Migración v1.33 — Reclamo de nickname para cuentas
-- registradas (corrección de fondo de la trampa invitado→registrado)
--
-- El caso real (2026-11-30, usuaria _Piciosa_): una invitada se
-- registra con correo usando SU MISMO nick. La cuenta se crea y
-- confirma sin problema, pero al primer ingreso la creación de su
-- perfil choca (23505, nickname_lower único) con su propio perfil
-- de INVITADA, que ocupa el nick, y el perfil de registrada nunca
-- nace: la usuaria vuelve siempre como invitada.
--
-- Principio: la identidad con correo CONFIRMADO manda sobre un
-- perfil invitado, que es efímero por diseño. Es el mismo espíritu
-- de claim_guest_nickname (v1.2/v1.25: un invitado reclama el nick
-- de otro invitado inactivo), pero en dirección contraria y con
-- una exigencia mayor: el reclamante debe ser una cuenta registrada
-- real (no anónima) con el correo confirmado. Un nick que ya
-- pertenece a OTRA cuenta registrada es intocable: la función
-- devuelve false y la app muestra «nickname en uso».
--
-- La app (services.dart, _createProfileWithClaim) invoca esta RPC
-- solo cuando la creación del perfil de una registrada falla por
-- nickname tomado; si la RPC libera el nick, reintenta una vez.
--
-- Idempotente: se puede ejecutar más de una vez sin daño.

create or replace function public.claim_registered_nickname(p_nickname text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_occ public.profiles%rowtype;
begin
  -- Sin sesión no hay reclamo.
  if v_uid is null then
    return false;
  end if;

  -- El reclamante debe ser una cuenta registrada con correo
  -- confirmado y NO anónima. Un invitado no puede usar esta vía
  -- (su reclamo es claim_guest_nickname, con espera de 15 min).
  if not exists (
    select 1 from auth.users u
     where u.id = v_uid
       and coalesce(u.is_anonymous, false) = false
       and u.email_confirmed_at is not null
  ) then
    return false;
  end if;

  -- ¿Quién ocupa el nick?
  select * into v_occ from public.profiles
   where nickname_lower = lower(p_nickname);
  if not found then
    return true;  -- nadie lo ocupa: nada que reclamar
  end if;
  if v_occ.uid = v_uid then
    return true;  -- ya es del propio llamante
  end if;
  if v_occ.is_guest = false then
    return false; -- nick de otra cuenta registrada: intocable
  end if;

  -- El ocupante es un perfil de invitado: se libera el nick
  -- borrando ese perfil efímero y la registrada puede nacer.
  delete from public.profiles where uid = v_occ.uid;
  return true;
end;
$$;

grant execute on function public.claim_registered_nickname(text) to authenticated;
