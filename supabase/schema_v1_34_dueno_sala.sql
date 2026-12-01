-- ONEchat migración v1.34 — Traspaso de la propiedad de una sala
-- (nombrar DUEÑO DE SALA desde la app)
--
-- El hueco (detectado 2026-11-30): Mario, dueño global, quiso
-- nombrar dueña de una sala a una usuaria conectada y la app no
-- se lo permitió. La causa era de punta a punta:
--  1) set_room_role (v1.7) rechazaba cualquier rol que no fuera
--     'moderator'/'member' y jamás tocaba rooms.owner_uid.
--  2) La ficha de usuario solo ofrecía «Hacer moderador» /
--     «Quitar moderador»; no existía botón de dueño.
-- La propiedad de una sala vive en rooms.owner_uid y se refleja
-- en room_members con role='owner'; esta migración agrega a
-- set_room_role la rama 'owner' que hace el traspaso completo.
--
-- Reglas de la rama 'owner':
--  - SOLO el dueño global de la plataforma puede traspasar
--    (profiles.global_role = 'owner'); ni el staff ni el dueño
--    actual de la sala pueden cederla por esta vía.
--  - El destino debe tener perfil.
--  - Si el destino ya es el dueño, es un no-op que devuelve true.
--  - El traspaso degrada al dueño anterior a 'member' en
--    room_members, actualiza rooms.owner_uid y deja al nuevo
--    dueño como 'owner' en room_members, con auditoría en
--    mod_actions (action='role', detail='owner').
--  - Las ramas 'moderator'/'member' conservan EXACTAMENTE el
--    comportamiento de v1.7 (incluida la protección que impide
--    tocar el rol del dueño de la sala por esa vía).
--  - Las salas sin dueño (General y Ayuda, owner_uid nulo)
--    también quedan cubiertas: si el dueño global decide
--    asignarlas algún día, la misma rama lo permite.

create or replace function public.set_room_role(
  p_room uuid, p_target uuid, p_role text)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_room public.rooms%rowtype;
begin
  -- ===== Rama nueva (v1.34): traspaso de la propiedad =====
  if p_role = 'owner' then
    -- Solo el dueño global puede traspasar una sala.
    if v_actor is null then return false; end if;
    if not exists (select 1 from public.profiles pr
                   where pr.uid = v_actor
                     and pr.global_role = 'owner') then
      return false;
    end if;
    -- El destino debe tener perfil.
    if not exists (select 1 from public.profiles pr
                   where pr.uid = p_target) then
      return false;
    end if;
    -- La sala debe existir.
    select * into v_room from public.rooms where id = p_room;
    if not found then return false; end if;
    -- Ya es su dueño: no-op.
    if v_room.owner_uid = p_target then return true; end if;
    -- El dueño anterior baja a miembro en room_members.
    update public.room_members set role = 'member'
     where room_id = p_room and role = 'owner' and uid <> p_target;
    -- La propiedad vive en rooms.owner_uid.
    update public.rooms set owner_uid = p_target where id = p_room;
    -- El nuevo dueño queda reflejado como 'owner' en room_members.
    insert into public.room_members (room_id, uid, role)
    values (p_room, p_target, 'owner')
    on conflict (room_id, uid) do update set role = 'owner';
    insert into public.mod_actions (actor_uid, target_uid, room_id, action, detail)
    values (v_actor, p_target, p_room, 'role', 'owner');
    return true;
  end if;

  -- ===== Comportamiento original (v1.7): moderator | member =====
  if p_role not in ('moderator', 'member') then return false; end if;
  if not public.can_manage_roles(p_room, auth.uid()) then return false; end if;
  if exists (select 1 from public.rooms r
             where r.id = p_room and r.owner_uid = p_target) then
    return false;
  end if;
  update public.room_members set role = p_role
   where room_id = p_room and uid = p_target;
  if not found then return false; end if;
  insert into public.mod_actions (actor_uid, target_uid, room_id, action, detail)
  values (auth.uid(), p_target, p_room, 'role', p_role);
  return true;
end $$;
grant execute on function public.set_room_role(uuid, uuid, text) to authenticated;
