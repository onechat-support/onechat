-- ONEchat migración v1.35 — Salas con HASTA DOS DUEÑOS
-- (amplía v1.34: no hay traspaso que reemplaza, hay co-dueños)
--
-- Cambio de modelo pedido por Mario (2026-11-30): una sala puede
-- tener hasta DOS dueños a la vez. La propiedad pasa a ser
-- «owner_uid u owner2_uid»:
--  - rooms.owner2_uid: segundo cupo de dueño (nullable, mismo
--    tipo y misma FK que owner_uid → profiles).
--  - owner_uid sigue siendo el cupo principal: si el principal
--    se libera y existe segundo dueño, el segundo pasa a
--    principal (desplazamiento) para que el primer cupo sea
--    siempre el de referencia.
--
-- Qué reemplaza esta migración:
--  1) set_room_role — versión DEFINITIVA con dos cupos
--     (sustituye a la de v1.34):
--     · p_role='owner' (solo el dueño global, igual que v1.34):
--       si el destino ya es dueño en cualquier cupo → true
--       (no-op); si owner_uid está libre → lo ocupa; si no, si
--       owner2_uid está libre → lo ocupa; si ambos están
--       ocupados → false. Agregar al segundo dueño NO baja al
--       primero. Upsert de room_members role='owner' y
--       auditoría (action='role', detail='owner') como en v1.34.
--     · p_role='moderator'/'member': comportamiento de v1.7,
--       con UNA diferencia: la guarda que devolvía false cuando
--       el destino era el dueño de la sala se reemplaza por la
--       liberación del cupo — si el destino ocupaba un cupo de
--       dueño, el cupo se libera (con desplazamiento del
--       segundo al primero si corresponde) y su fila de
--       room_members queda con el rol nuevo.
--  2) TODAS las funciones del esquema que miraban
--     rooms.owner_uid, para que traten a AMBOS dueños con los
--     mismos poderes y protecciones:
--     · can_moderate (v1.7) y can_manage_roles (v1.7): el
--       segundo dueño también modera y gestiona roles.
--     · moderate_member (versión viva de v1.22): un dueño (de
--       cualquier cupo) solo puede ser moderado por staff
--       global, como ya regía para el principal.
--     · notify_moderation (v1.22): los avisos de moderación
--       llegan también al segundo dueño.
--     · my_power_status (v1.17): ser segundo dueño también
--       cuenta como «tener poder» (ficha de conducta/centro).
--     · purge_user_data (v1.21): al borrar su cuenta, un dueño
--       libera su cupo; si era el principal y hay segundo, el
--       segundo pasa a principal (sin esto, la FK de
--       owner2_uid bloquearía el borrado del perfil).
--     · dashboard_my_rooms y dashboard_room (v1.29): el
--       segundo dueño ve sus salas como 'owner', entra al
--       panel de sala con alcance 'owner' y figura como
--       'owner' en el equipo y en las conexiones del equipo.
--  Nota: las políticas RLS de rooms en schema_v1_policies.sql
--  mencionan owner_uid, pero no son funciones y la app no crea
--  ni edita salas por esa vía; quedan fuera de esta migración.

-- ---------- 1) Segundo cupo de dueño ----------
alter table public.rooms
  add column if not exists owner2_uid uuid references public.profiles(uid);

-- ---------- 2) set_room_role definitivo (dos cupos) ----------
create or replace function public.set_room_role(
  p_room uuid, p_target uuid, p_role text)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_room public.rooms%rowtype;
begin
  -- ===== Rama 'owner': sumar un dueño (hasta dos cupos) =====
  if p_role = 'owner' then
    -- Solo el dueño global puede nombrar dueños de sala.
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
    -- Ya es dueño en algún cupo: no-op.
    if v_room.owner_uid = p_target or v_room.owner2_uid = p_target then
      return true;
    end if;
    -- Primer cupo libre; si no, el segundo; ambos ocupados → false.
    -- Agregar al segundo dueño NO baja al primero.
    if v_room.owner_uid is null then
      update public.rooms set owner_uid = p_target where id = p_room;
    elsif v_room.owner2_uid is null then
      update public.rooms set owner2_uid = p_target where id = p_room;
    else
      return false;
    end if;
    -- El nuevo dueño queda reflejado como 'owner' en room_members.
    insert into public.room_members (room_id, uid, role)
    values (p_room, p_target, 'owner')
    on conflict (room_id, uid) do update set role = 'owner';
    insert into public.mod_actions (actor_uid, target_uid, room_id, action, detail)
    values (v_actor, p_target, p_room, 'role', 'owner');
    return true;
  end if;

  -- ===== moderator | member (v1.7 + liberación de cupo) =====
  if p_role not in ('moderator', 'member') then return false; end if;
  if not public.can_manage_roles(p_room, v_actor) then return false; end if;
  -- Primero el rol en room_members: si no hay fila, nada cambia.
  update public.room_members set role = p_role
   where room_id = p_room and uid = p_target;
  if not found then return false; end if;
  -- Si el destino ocupaba un cupo de dueño, se libera; si se
  -- libera el principal y hay segundo dueño, el segundo pasa a
  -- principal y el segundo cupo queda vacío.
  update public.rooms set
    owner_uid = case when owner_uid = p_target
                     then owner2_uid else owner_uid end,
    owner2_uid = case when owner_uid = p_target then null
                      when owner2_uid = p_target then null
                      else owner2_uid end
   where id = p_room
     and (owner_uid = p_target or owner2_uid = p_target);
  insert into public.mod_actions (actor_uid, target_uid, room_id, action, detail)
  values (v_actor, p_target, p_room, 'role', p_role);
  return true;
end $$;
grant execute on function public.set_room_role(uuid, uuid, text) to authenticated;

-- ---------- 3) can_moderate: ambos dueños moderan ----------
create or replace function public.can_moderate(p_room uuid, p_uid uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select
    exists (select 1 from public.profiles pr
            where pr.uid = p_uid and pr.global_role in ('staff', 'owner'))
    or exists (select 1 from public.rooms r
               where r.id = p_room
                 and (r.owner_uid = p_uid or r.owner2_uid = p_uid))
    or exists (select 1 from public.room_members m
               where m.room_id = p_room and m.uid = p_uid
                 and m.role in ('owner', 'moderator'));
$$;
grant execute on function public.can_moderate(uuid, uuid) to anon, authenticated;

-- ---------- 4) can_manage_roles: ambos dueños gestionan ----------
create or replace function public.can_manage_roles(p_room uuid, p_uid uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select
    exists (select 1 from public.profiles pr
            where pr.uid = p_uid and pr.global_role in ('staff', 'owner'))
    or exists (select 1 from public.rooms r
               where r.id = p_room
                 and (r.owner_uid = p_uid or r.owner2_uid = p_uid));
$$;
grant execute on function public.can_manage_roles(uuid, uuid) to anon, authenticated;

-- ---------- 5) moderate_member: protección a ambos dueños ----------
-- Base: la versión viva de v1.22 (sanción + aviso de sistema +
-- notificación con alcance). Único cambio: la protección «el
-- dueño de la sala solo puede ser moderado por staff global»
-- cubre a los dos cupos.
create or replace function public.moderate_member(
  p_room uuid, p_target uuid, p_action text,
  p_minutes int default null, p_detail text default null)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_actor_nick text;
  v_target_nick text;
  v_room_name text;
begin
  if v_actor is null or p_target = v_actor then return false; end if;
  if not public.can_moderate(p_room, v_actor) then return false; end if;
  -- El dueño de la sala (cualquier cupo) solo puede ser
  -- moderado por staff global.
  if exists (select 1 from public.rooms r
             where r.id = p_room
               and (r.owner_uid = p_target or r.owner2_uid = p_target))
     and not exists (select 1 from public.profiles pr
                     where pr.uid = v_actor
                       and pr.global_role in ('staff', 'owner')) then
    return false;
  end if;
  -- El staff global solo puede ser moderado por el dueño de la plataforma.
  if exists (select 1 from public.profiles pr
             where pr.uid = p_target and pr.global_role in ('staff', 'owner'))
     and not exists (select 1 from public.profiles pr
                     where pr.uid = v_actor and pr.global_role = 'owner') then
    return false;
  end if;

  if p_action = 'mute' then
    if p_minutes is null or p_minutes <= 0 then return false; end if;
    insert into public.room_members (room_id, uid, muted_until)
    values (p_room, p_target, now() + (p_minutes || ' minutes')::interval)
    on conflict (room_id, uid)
    do update set muted_until = excluded.muted_until;
  elsif p_action = 'unmute' then
    update public.room_members set muted_until = null
     where room_id = p_room and uid = p_target;
  elsif p_action = 'ban' then
    insert into public.room_members (room_id, uid, banned_at)
    values (p_room, p_target, now())
    on conflict (room_id, uid)
    do update set banned_at = excluded.banned_at;
  elsif p_action = 'unban' then
    update public.room_members set banned_at = null
     where room_id = p_room and uid = p_target;
  elsif p_action = 'kick' then
    delete from public.room_members
     where room_id = p_room and uid = p_target and banned_at is null;
    if not found then return false; end if;
  elsif p_action = 'feature' then
    insert into public.room_members (room_id, uid, featured_until)
    values (p_room, p_target, now() + interval '7 days')
    on conflict (room_id, uid)
    do update set featured_until = excluded.featured_until;
  elsif p_action = 'unfeature' then
    update public.room_members set featured_until = null
     where room_id = p_room and uid = p_target;
  else
    return false;
  end if;

  insert into public.mod_actions (actor_uid, target_uid, room_id, action, detail)
  values (v_actor, p_target, p_room, p_action, p_detail);

  -- Punto 12: aviso de sistema en la sala, sin mostrar el nick.
  if p_action = 'mute' then
    insert into public.room_messages (room_id, sender_uid, kind, body)
    values (p_room, null, 'system', 'mod:mute');
  elsif p_action = 'ban' then
    insert into public.room_messages (room_id, sender_uid, kind, body)
    values (p_room, null, 'system', 'mod:ban');
  end if;

  -- Punto 10: aviso al equipo con alcance por rol.
  select nickname into v_actor_nick from public.profiles where uid = v_actor;
  select nickname into v_target_nick from public.profiles where uid = p_target;
  select name into v_room_name from public.rooms where id = p_room;
  perform public.notify_moderation(p_room, jsonb_build_object(
    'action', p_action,
    'room_id', p_room,
    'room_name', v_room_name,
    'actor_nickname', v_actor_nick,
    'target_nickname', v_target_nick,
    'minutes', p_minutes));

  return true;
end $$;
grant execute on function public.moderate_member(uuid, uuid, text, int, text)
  to authenticated;

-- ---------- 6) notify_moderation: avisa a ambos dueños ----------
create or replace function public.notify_moderation(
  p_room uuid, p_payload jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  insert into public.notifications (uid, kind, payload)
  select distinct u.uid, 'moderation', p_payload
  from (
    select pr.uid as uid from public.profiles pr
     where pr.global_role in ('staff', 'owner')
    union
    select r.owner_uid from public.rooms r
     where r.id = p_room and r.owner_uid is not null
    union
    select r.owner2_uid from public.rooms r
     where r.id = p_room and r.owner2_uid is not null
    union
    select m.uid from public.room_members m
     where m.room_id = p_room and m.role in ('owner', 'moderator')
  ) u;
end $$;
revoke execute on function public.notify_moderation(uuid, jsonb)
  from public, anon, authenticated;

-- ---------- 7) my_power_status: el segundo cupo también es poder ----------
create or replace function public.my_power_status()
returns jsonb
language sql stable security definer set search_path = public
as $$
  select jsonb_build_object(
    'has_power',
      exists (select 1 from public.profiles
               where uid = auth.uid()
                 and global_role in ('staff', 'owner'))
      or exists (select 1 from public.room_members
                  where uid = auth.uid()
                    and role in ('owner', 'moderator'))
      or exists (select 1 from public.rooms
                  where owner_uid = auth.uid()
                     or owner2_uid = auth.uid()),
    'conduct_accepted',
      coalesce((select conduct_accepted_at is not null
                  from public.profiles where uid = auth.uid()), false),
    'center_visible',
      exists (select 1 from public.profiles
               where uid = auth.uid()
                 and global_role in ('staff', 'owner'))
      or exists (select 1 from public.room_members
                  where uid = auth.uid()
                    and role in ('owner', 'moderator'))
      or exists (select 1 from public.rooms
                  where owner_uid = auth.uid()
                     or owner2_uid = auth.uid()),
    'is_owner',
      exists (select 1 from public.profiles
               where uid = auth.uid() and global_role = 'owner')
  );
$$;
grant execute on function public.my_power_status() to authenticated;

-- ---------- 8) purge_user_data: libera/desplaza los cupos ----------
-- Base: v1.21. Cambia solo el trato de las salas propias: se
-- libera el segundo cupo si era suyo; si era el principal y hay
-- segundo dueño, el segundo pasa a principal; si no hay segundo,
-- el cupo principal queda vacío (como en v1.21).
create or replace function public.purge_user_data(p_uid uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_owner uuid;
begin
  select uid into v_owner from public.profiles
    where global_role = 'owner' order by created_at limit 1;
  update public.rooms set owner2_uid = null where owner2_uid = p_uid;
  update public.rooms set owner_uid = owner2_uid, owner2_uid = null
    where owner_uid = p_uid and owner2_uid is not null;
  update public.rooms set owner_uid = null where owner_uid = p_uid;
  if v_owner is not null and v_owner <> p_uid then
    update public.platform_bans set applied_by = v_owner
      where applied_by = p_uid;
  else
    delete from public.platform_bans where applied_by = p_uid;
  end if;
  update public.platform_bans set lifted_by = null
    where lifted_by = p_uid;
  update public.reports_center set target_uid = null
    where target_uid = p_uid;
  update public.reports_center set resolved_by = null
    where resolved_by = p_uid;
  delete from public.room_messages where sender_uid = p_uid;
  delete from public.whispers
    where sender_uid = p_uid or target_uid = p_uid;
  delete from public.profiles where uid = p_uid;
end $$;

revoke execute on function public.purge_user_data(uuid)
  from public, anon, authenticated;
grant execute on function public.purge_user_data(uuid)
  to service_role;

-- ---------- 9) dashboard_my_rooms: el segundo dueño ve sus salas ----------
create or replace function public.dashboard_my_rooms()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_staff boolean;
  v_out jsonb;
begin
  if v_uid is null then
    return jsonb_build_object('error', 'forbidden');
  end if;
  v_staff := public.is_global_staff(v_uid);

  select coalesce(jsonb_agg(x order by x.name), '[]'::jsonb) into v_out
  from (
    select r.id as id, r.name as name,
           case
             when v_staff then 'staff'
             when r.owner_uid = v_uid or r.owner2_uid = v_uid then 'owner'
             else 'moderator'
           end as my_role
      from public.rooms r
     where v_staff
        or r.owner_uid = v_uid
        or r.owner2_uid = v_uid
        or exists (select 1 from public.room_members m
                    where m.room_id = r.id and m.uid = v_uid
                      and m.role in ('owner', 'moderator'))
  ) x;
  return jsonb_build_object(
    'is_staff', v_staff,
    'rooms', coalesce(v_out, '[]'::jsonb));
end;
$$;
grant execute on function public.dashboard_my_rooms() to authenticated;

-- ---------- 10) dashboard_room: alcance y equipo con dos dueños ----------
create or replace function public.dashboard_room(p_room uuid)
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_tz  text := 'America/Los_Angeles';
  v_today date := (now() at time zone 'America/Los_Angeles')::date;
  v_staff boolean;
  v_scope text;
  v_room record;
  v_out jsonb;
begin
  if v_uid is null then
    return jsonb_build_object('error', 'forbidden');
  end if;
  select * into v_room from public.rooms where id = p_room;
  if v_room is null then
    return jsonb_build_object('error', 'not_found');
  end if;

  v_staff := public.is_global_staff(v_uid);
  if v_staff then
    v_scope := 'global';
  elsif v_room.owner_uid = v_uid or v_room.owner2_uid = v_uid then
    v_scope := 'owner';
  elsif exists (select 1 from public.room_members m
                 where m.room_id = p_room and m.uid = v_uid
                   and m.role in ('owner', 'moderator')) then
    v_scope := 'moderator';
  else
    return jsonb_build_object('error', 'forbidden');
  end if;

  select jsonb_build_object(
    'room', jsonb_build_object('id', v_room.id, 'name', v_room.name),
    'my_scope', v_scope,
    'messages_3h',
      (select count(*) from public.room_messages
        where room_id = p_room
          and created_at >= now() - interval '3 hours'),
    'members_now',
      (select count(*) from public.room_members where room_id = p_room),
    'sanctioned_now',
      (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
         select p.nickname as nickname,
                case when m.banned_at is not null then 'ban'
                     else 'mute' end as kind,
                case when m.banned_at is not null then null
                     else m.muted_until end as until
           from public.room_members m
           join public.profiles p on p.uid = m.uid
          where m.room_id = p_room
            and (m.banned_at is not null
                 or (m.muted_until is not null and m.muted_until > now()))
          order by p.nickname) x),
    'history',
      (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
         select pa.nickname as actor,
                pt.nickname as target,
                a.action as action,
                a.detail as detail,
                a.created_at as at
           from public.mod_actions a
           left join public.profiles pa on pa.uid = a.actor_uid
           left join public.profiles pt on pt.uid = a.target_uid
          where a.room_id = p_room
          order by a.created_at desc limit 40) x),
    'moderators',
      (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
         select t.nickname as nickname,
                t.role as role,
                t.actions_total as actions_total,
                t.actions_7d as actions_7d,
                t.connections_7d as connections_7d,
                t.active_days_7d as active_days_7d,
                t.last_seen as last_seen
           from (
             select p.nickname,
                    case when v_room.owner_uid = p.uid
                           or v_room.owner2_uid = p.uid then 'owner'
                         else coalesce(m.role, 'moderator') end as role,
                    (select count(*) from public.mod_actions a
                      where a.actor_uid = p.uid
                        and a.room_id = p_room) as actions_total,
                    (select count(*) from public.mod_actions a
                      where a.actor_uid = p.uid and a.room_id = p_room
                        and a.created_at >= now() - interval '7 days')
                      as actions_7d,
                    (select count(*) from public.connection_log c
                      where c.uid = p.uid
                        and c.created_at >= now() - interval '7 days')
                      as connections_7d,
                    (select count(distinct (c.created_at at time zone v_tz)::date)
                       from public.connection_log c
                      where c.uid = p.uid
                        and c.created_at >= now() - interval '7 days')
                      as active_days_7d,
                    (select max(c.created_at) from public.connection_log c
                      where c.uid = p.uid) as last_seen
               from public.profiles p
               left join public.room_members m
                 on m.room_id = p_room and m.uid = p.uid
              where v_room.owner_uid = p.uid
                 or v_room.owner2_uid = p.uid
                 or (m.role is not null and m.role in ('owner', 'moderator'))
           ) t
          order by t.actions_7d desc, t.connections_7d desc, t.nickname) x),
    'mod_today',
      (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
         select p.nickname as nickname,
                count(*) as connections,
                min(c.created_at) as first_at,
                max(c.created_at) as last_at
           from public.connection_log c
           join public.profiles p on p.uid = c.uid
          where (c.created_at at time zone v_tz)::date = v_today
            and (c.uid = v_room.owner_uid
                 or c.uid = v_room.owner2_uid
                 or exists (select 1 from public.room_members m
                             where m.room_id = p_room and m.uid = c.uid
                               and m.role in ('owner', 'moderator')))
          group by p.nickname order by connections desc) x)
  ) into v_out;
  return v_out;
end;
$$;
grant execute on function public.dashboard_room(uuid) to authenticated;
