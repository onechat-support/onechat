-- ONEchat · Migración v1.38 — Privados grupales
-- Pedido de Mario, 2026-12-01 (diseño aprobado en
-- docs/PRIVADOS-GRUPALES-VIABILIDAD.md):
--  · El botón «Invitar a esta conversación» CONVIERTE el privado
--    1:1 en un grupo pequeño EN EL LUGAR, conservando el historial.
--  · Invitación CON ACEPTACIÓN (patrón Gato/Cine): nadie entra a
--    un grupo sin decir que sí. La invitación respeta el
--    interruptor de privados cerrados del invitado con la
--    excepción de favoritos (dm_allowed, v1.22).
--  · Tope de 12 miembros, validado EN EL SERVIDOR al invitar y
--    al aceptar.
--  · En el grupo funcionan mensajes, reacciones, notas de voz y
--    zumbido grupal. Gato y Cine juntos quedan solo en el 1:1
--    (la app oculta sus botones; el servidor no cambia).
--  · El creador puede renombrar el grupo y retirar miembros;
--    cualquiera puede invitar y salir. Si el creador sale, el
--    grupo continúa: la creación pasa al miembro más antiguo.
--
-- Modelo:
--  · conversations.kind: 'dm' (la pareja de siempre) | 'group'.
--  · conversations.title: nombre del grupo (nullable; si es
--    null, la app compone el rótulo con los nicks de miembros).
--  · conversations.created_by: quién convirtió (el «creador»).
--  · conversation_members: membresía de los grupos. Al convertir
--    se siembra con la pareja. En los grupos SOLO manda la
--    membresía (is_conv_participant: la vía user_a/user_b es
--    solo para kind='dm'), así salir del grupo o ser retirado
--    quita el acceso de verdad también a la pareja original,
--    y ninguna política del 1:1 se debilita.
--  · group_invites: invitaciones con estado
--    pending|accepted|declined y como máximo UNA pendiente por
--    (conversación, invitado) — índice único parcial.
--  · Mensajes de sistema del grupo: direct_messages kind='system'
--    con el código en el cuerpo, el mismo patrón de las salas:
--      'sys:created'          (sender = creador)
--      'sys:joined'           (sender = quien aceptó)
--      'sys:left'             (sender = quien salió)
--      'sys:removed:<uid>'    (sender = creador; uid = retirado)
--    Solo el servidor los inserta: la política de INSERT de
--    clientes prohíbe kind='system'.
--
-- Ajustes colaterales (documentados en docs/PRIVADOS-GRUPALES.md):
--  · dm_privacy_guard y nudge_guard: en grupos no aplica la
--    regla de la pareja (la membresía la impone RLS + RPCs).
--  · stats_on_dm (logros): el zumbido grupal solo suma
--    «enviados» al emisor; no se le acredita un «recibido» a la
--    pareja original.
--  · clear_my_private_history: los 1:1 se borran al salir como
--    siempre; de los grupos solo se sale (la fila de membresía
--    se borra y el grupo continúa sin esa persona).

-- ============ 1) conversations: kind / title / created_by ====
alter table public.conversations
  add column if not exists kind text not null default 'dm';
alter table public.conversations
  add column if not exists title text;
alter table public.conversations
  add column if not exists created_by uuid
    references public.profiles(uid) on delete set null;

do $$
begin
  alter table public.conversations
    add constraint conversations_kind_check
    check (kind in ('dm', 'group'));
exception when duplicate_object then null;
end $$;

-- La UNIQUE (user_a, user_b) original impediría crear un 1:1
-- nuevo entre dos personas cuyo privado ya se convirtió en
-- grupo. Se reemplaza por un índice único PARCIAL: una sola
-- conversación kind='dm' por pareja; grupos, los que haya.
do $$
declare v_name text;
begin
  select conname into v_name
    from pg_constraint
   where conrelid = 'public.conversations'::regclass
     and contype = 'u'
     and pg_get_constraintdef(oid) like 'UNIQUE (user_a, user_b)%';
  if v_name is not null then
    execute format(
      'alter table public.conversations drop constraint %I',
      v_name);
  end if;
end $$;
create unique index if not exists conversations_one_dm_per_pair_idx
  on public.conversations (user_a, user_b)
  where kind = 'dm';

-- ============ 2) Membresía e invitaciones ===================
create table if not exists public.conversation_members (
  conversation_id uuid not null
    references public.conversations(id) on delete cascade,
  uid             uuid not null
    references public.profiles(uid) on delete cascade,
  invited_by      uuid
    references public.profiles(uid) on delete set null,
  joined_at       timestamptz not null default now(),
  primary key (conversation_id, uid)
);
create index if not exists conv_members_uid_idx
  on public.conversation_members (uid);

create table if not exists public.group_invites (
  id              uuid primary key default gen_random_uuid(),
  conversation_id uuid not null
    references public.conversations(id) on delete cascade,
  invitee_uid     uuid not null
    references public.profiles(uid) on delete cascade,
  invited_by      uuid not null
    references public.profiles(uid) on delete cascade,
  status          text not null default 'pending'
    check (status in ('pending', 'accepted', 'declined')),
  created_at      timestamptz not null default now(),
  responded_at    timestamptz
);
create unique index if not exists group_invites_one_pending_idx
  on public.group_invites (conversation_id, invitee_uid)
  where status = 'pending';
create index if not exists group_invites_invitee_idx
  on public.group_invites (invitee_uid, status);

alter table public.conversation_members enable row level security;
alter table public.group_invites enable row level security;

-- ============ 3) kind 'system' en direct_messages ============
alter table public.direct_messages
  drop constraint if exists direct_messages_kind_check;
alter table public.direct_messages
  add constraint direct_messages_kind_check
  check (kind in ('text', 'voice', 'nudge', 'system'));

-- ============ 4) Ayudantes (security definer) ================
-- Participante de una conversación: en un 1:1 (kind='dm'), la
-- pareja de siempre; en un grupo, SOLO los miembros (la pareja
-- original queda sembrada como miembro al convertir, y así
-- «salir del grupo» o ser retirado les quita el acceso de
-- verdad). Definer para que las políticas no recursen
-- (el dueño no está sujeto a RLS), mismo patrón que
-- is_global_staff (v1.29).
create or replace function public.is_conv_participant(
  p_conv uuid, p_uid uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
           select 1 from public.conversations c
            where c.id = p_conv
              and c.kind = 'dm'
              and (c.user_a = p_uid or c.user_b = p_uid))
      or exists (
           select 1 from public.conversation_members m
            where m.conversation_id = p_conv and m.uid = p_uid);
$$;
revoke execute on function public.is_conv_participant(uuid, uuid)
  from public;
grant execute on function public.is_conv_participant(uuid, uuid)
  to authenticated;

create or replace function public.conv_member_count(p_conv uuid)
returns int
language sql stable security definer set search_path = public
as $$
  select count(*)::int from public.conversation_members
   where conversation_id = p_conv;
$$;
revoke execute on function public.conv_member_count(uuid)
  from public;
grant execute on function public.conv_member_count(uuid)
  to authenticated;

-- Mensaje de sistema del grupo (solo lo llaman las RPC de esta
-- migración; valida membresía por defensa en profundidad).
create or replace function public.group_system_msg(
  p_conv uuid, p_actor uuid, p_code text, p_target uuid default null)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_conv_participant(p_conv, p_actor) then
    return;
  end if;
  insert into public.direct_messages
    (conversation_id, sender_uid, kind, body)
  values
    (p_conv, p_actor, 'system',
     'sys:' || p_code ||
       case when p_target is not null
            then ':' || p_target::text else '' end);
end $$;
revoke execute on function
  public.group_system_msg(uuid, uuid, text, uuid) from public;
grant execute on function
  public.group_system_msg(uuid, uuid, text, uuid) to authenticated;

-- ============ 5) RLS: pareja O miembros ======================
-- conversations: lectura para participantes (antes: solo pareja).
-- OJO: la rama de la pareja va SOBRE LA FILA (sin escanear la
-- propia tabla): con is_conv_participant() el INSERT...RETURNING
-- de una conversación nueva fallaba con 42501, porque la fila
-- recién insertada aún no es visible para un escaneo dentro de
-- la misma sentencia (lo cazó la batería de pruebas el mismo
-- día; la rama de miembros escanea OTRA tabla, sin problema).
drop policy if exists conversations_select_participant
  on public.conversations;
create policy conversations_select_participant
  on public.conversations
  for select using (
    (kind = 'dm' and (user_a = auth.uid() or user_b = auth.uid()))
    or exists (select 1 from public.conversation_members m
                where m.conversation_id = id
                  and m.uid = auth.uid()));
-- (El INSERT de conversaciones sigue siendo solo de pareja:
--  los grupos nacen por conversión vía RPC, nunca por insert
--  directo. Sin política de UPDATE/DELETE para clientes:
--  renombrar/salir/retirar van por RPC.)

-- direct_messages: lectura para participantes.
drop policy if exists dm_only_participants
  on public.direct_messages;
create policy dm_only_participants
  on public.direct_messages
  for select using (
    public.is_conv_participant(conversation_id, auth.uid()));

-- direct_messages: alta de cliente — como la v1.18 (destierro +
-- congelamientos de Centinel intactos) pero con membresía de
-- grupo y SIN kind='system' (reservado al servidor).
drop policy if exists dm_insert_sender on public.direct_messages;
create policy dm_insert_sender
  on public.direct_messages
  for insert with check (
    auth.uid() = sender_uid
    and kind <> 'system'
    and not public.account_banned(auth.uid())
    and not public.safety_user_blocked(auth.uid())
    and not public.safety_pair_blocked(conversation_id, auth.uid())
    and public.is_conv_participant(conversation_id, auth.uid())
  );

-- Marcar leídos: cualquier participante que no envió el mensaje.
drop policy if exists dm_mark_read on public.direct_messages;
create policy dm_mark_read
  on public.direct_messages
  for update using (
    sender_uid <> auth.uid()
    and public.is_conv_participant(conversation_id, auth.uid())
  ) with check (
    sender_uid <> auth.uid()
    and public.is_conv_participant(conversation_id, auth.uid())
  );

-- Reacciones (v1.36): mismas cuatro políticas, con membresía.
drop policy if exists dm_reactions_select_participants
  on public.dm_reactions;
create policy dm_reactions_select_participants
  on public.dm_reactions
  for select using (
    exists (select 1 from public.direct_messages dm
             where dm.id = message_id
               and public.is_conv_participant(
                     dm.conversation_id, auth.uid()))
  );
drop policy if exists dm_reactions_insert_own
  on public.dm_reactions;
create policy dm_reactions_insert_own
  on public.dm_reactions
  for insert with check (
    auth.uid() = uid
    and exists (select 1 from public.direct_messages dm
                 where dm.id = message_id
                   and public.is_conv_participant(
                         dm.conversation_id, auth.uid()))
  );
drop policy if exists dm_reactions_update_own
  on public.dm_reactions;
create policy dm_reactions_update_own
  on public.dm_reactions
  for update using (
    auth.uid() = uid
    and exists (select 1 from public.direct_messages dm
                 where dm.id = message_id
                   and public.is_conv_participant(
                         dm.conversation_id, auth.uid()))
  ) with check (
    auth.uid() = uid
    and exists (select 1 from public.direct_messages dm
                 where dm.id = message_id
                   and public.is_conv_participant(
                         dm.conversation_id, auth.uid()))
  );
-- (dm_reactions_delete_own no cambia: solo la propia fila.)

-- Membresía: lectura para participantes; altas/bajas solo por RPC.
drop policy if exists conv_members_select_participants
  on public.conversation_members;
create policy conv_members_select_participants
  on public.conversation_members
  for select using (
    public.is_conv_participant(conversation_id, auth.uid()));
grant select on public.conversation_members to authenticated;
revoke insert, update, delete
  on public.conversation_members from authenticated;

-- Invitaciones: las ve el invitado y los participantes del
-- grupo; altas/bajas solo por RPC.
drop policy if exists group_invites_select
  on public.group_invites;
create policy group_invites_select
  on public.group_invites
  for select using (
    invitee_uid = auth.uid()
    or public.is_conv_participant(conversation_id, auth.uid()));
grant select on public.group_invites to authenticated;
revoke insert, update, delete
  on public.group_invites from authenticated;

-- ============ 6) Guardas: la pareja no manda en grupos =======
create or replace function public.dm_privacy_guard()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_other uuid;
  v_kind  text;
begin
  select kind into v_kind
    from public.conversations c where c.id = NEW.conversation_id;
  -- En un grupo la privacidad la gobierna la membresía (RLS +
  -- invitaciones con aceptación), no el interruptor de la
  -- pareja: se deja pasar.
  if v_kind = 'group' then
    return NEW;
  end if;
  select case when c.user_a = NEW.sender_uid then c.user_b
              else c.user_a end
    into v_other
    from public.conversations c where c.id = NEW.conversation_id;
  if v_other is not null
     and not public.dm_allowed(NEW.sender_uid, v_other) then
    raise exception 'dm_closed' using errcode = 'P0001';
  end if;
  return NEW;
end $$;

create or replace function public.nudge_guard()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_other uuid;
  v_kind  text;
begin
  if new.kind <> 'nudge' then
    return new;
  end if;
  select kind into v_kind
    from public.conversations c where c.id = new.conversation_id;
  -- Zumbido grupal: sacude a todos los miembros; el interruptor
  -- personal de cada receptor lo respeta su propio cliente al
  -- reproducir el efecto (como ya hace el nivel global).
  if v_kind = 'group' then
    return new;
  end if;
  select case when c.user_a = new.sender_uid then c.user_b
              else c.user_a end
    into v_other
    from public.conversations c
   where c.id = new.conversation_id;
  if v_other is not null
     and not public.nudges_allowed(new.sender_uid, v_other) then
    raise exception 'nudges_closed' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

-- ============ 7) Logros: zumbido grupal sin «recibido» =======
create or replace function public.stats_on_dm()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_a     uuid;
  v_b     uuid;
  v_other uuid;
  v_kind  text;
begin
  if new.kind <> 'nudge' then return new; end if;
  perform public.stats_touch(new.sender_uid);
  select user_a, user_b, kind into v_a, v_b, v_kind
    from public.conversations where id = new.conversation_id;
  update public.user_stats
     set nudges_sent = nudges_sent + 1
   where uid = new.sender_uid;
  -- En un grupo no hay «el otro»: no se acredita recibido a
  -- nadie (antes habría caído en la pareja original).
  if v_kind = 'group' then
    return new;
  end if;
  v_other := case when v_a = new.sender_uid then v_b else v_a end;
  if v_other is not null then
    perform public.stats_touch(v_other);
    update public.user_stats
       set nudges_received = nudges_received + 1
     where uid = v_other;
  end if;
  return new;
end;
$$;

-- ============ 8) Limpiar privados al salir ===================
create or replace function public.clear_my_private_history()
returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return; end if;
  -- Los 1:1 se borran completos, como siempre (la cascada se
  -- lleva mensajes y sesiones de cine).
  delete from public.conversations
   where kind = 'dm'
     and (user_a = auth.uid() or user_b = auth.uid());
  -- De los grupos solo se sale: el grupo continúa sin mí.
  delete from public.conversation_members
   where uid = auth.uid();
end $$;

-- ============ 9) RPCs de grupos ==============================
-- Convertir un 1:1 en grupo (en el lugar, con su historial).
create or replace function public.convert_to_group(
  p_conversation uuid)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_conv public.conversations%rowtype;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  select * into v_conv from public.conversations
   where id = p_conversation;
  if not found
     or not (v_conv.user_a = v_uid or v_conv.user_b = v_uid) then
    raise exception 'not_participant';
  end if;
  if v_conv.kind = 'group' then
    return true;  -- ya es grupo: nada que hacer
  end if;
  update public.conversations
     set kind = 'group', created_by = v_uid
   where id = p_conversation;
  insert into public.conversation_members
    (conversation_id, uid, invited_by)
  values
    (p_conversation, v_conv.user_a, v_uid),
    (p_conversation, v_conv.user_b, v_uid)
  on conflict do nothing;
  perform public.group_system_msg(p_conversation, v_uid, 'created');
  return true;
end $$;
revoke execute on function public.convert_to_group(uuid)
  from public;
grant execute on function public.convert_to_group(uuid)
  to authenticated;

-- Invitar a un grupo. Solo miembros; respeta privados cerrados
-- del invitado (dm_allowed: dm_open o soy su favorito); tope 12.
create or replace function public.invite_to_group(
  p_conversation uuid, p_invitee uuid)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_kind text;
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  select kind into v_kind from public.conversations
   where id = p_conversation;
  if v_kind is null then
    raise exception 'not_found';
  end if;
  if v_kind <> 'group' then
    raise exception 'not_group';
  end if;
  if not public.is_conv_participant(p_conversation, v_uid) then
    raise exception 'not_participant';
  end if;
  if p_invitee = v_uid then
    raise exception 'cannot_invite_self';
  end if;
  if not exists (select 1 from public.profiles
                  where uid = p_invitee) then
    raise exception 'not_found';
  end if;
  if public.is_conv_participant(p_conversation, p_invitee) then
    raise exception 'already_member';
  end if;
  if exists (select 1 from public.group_invites
              where conversation_id = p_conversation
                and invitee_uid = p_invitee
                and status = 'pending') then
    raise exception 'already_invited';
  end if;
  if public.conv_member_count(p_conversation) >= 12 then
    raise exception 'group_full' using errcode = 'P0001';
  end if;
  -- La regla de siempre para abrirle un privado a alguien:
  -- si tiene los privados cerrados y no soy su favorito, la
  -- invitación ni siquiera sale.
  if not public.dm_allowed(v_uid, p_invitee) then
    raise exception 'dm_closed' using errcode = 'P0001';
  end if;
  insert into public.group_invites
    (conversation_id, invitee_uid, invited_by)
  values (p_conversation, p_invitee, v_uid)
  returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.invite_to_group(uuid, uuid)
  from public;
grant execute on function public.invite_to_group(uuid, uuid)
  to authenticated;

-- Responder una invitación. Al aceptar: alta en miembros
-- (revalidando el tope) + mensaje de sistema «se unió».
create or replace function public.respond_group_invite(
  p_invite uuid, p_accept boolean)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_inv public.group_invites%rowtype;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  select * into v_inv from public.group_invites
   where id = p_invite;
  if not found or v_inv.invitee_uid <> v_uid then
    raise exception 'not_invitee';
  end if;
  if v_inv.status <> 'pending' then
    raise exception 'invite_not_pending';
  end if;
  if not p_accept then
    update public.group_invites
       set status = 'declined', responded_at = now()
     where id = p_invite;
    return v_inv.conversation_id;
  end if;
  if not public.is_conv_participant(v_inv.conversation_id, v_uid)
  then
    if public.conv_member_count(v_inv.conversation_id) >= 12 then
      raise exception 'group_full' using errcode = 'P0001';
    end if;
    insert into public.conversation_members
      (conversation_id, uid, invited_by)
    values (v_inv.conversation_id, v_uid, v_inv.invited_by)
    on conflict do nothing;
  end if;
  update public.group_invites
     set status = 'accepted', responded_at = now()
   where id = p_invite;
  perform public.group_system_msg(
    v_inv.conversation_id, v_uid, 'joined');
  return v_inv.conversation_id;
end $$;
revoke execute on function
  public.respond_group_invite(uuid, boolean) from public;
grant execute on function
  public.respond_group_invite(uuid, boolean) to authenticated;

-- Salir del grupo. Si sale el creador, la creación pasa al
-- miembro más antiguo que quede; si no queda nadie, el grupo
-- se borra con su historial.
create or replace function public.leave_group(p_conversation uuid)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_created_by uuid;
  v_next uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if not exists (select 1 from public.conversation_members
                  where conversation_id = p_conversation
                    and uid = v_uid) then
    raise exception 'not_member';
  end if;
  perform public.group_system_msg(p_conversation, v_uid, 'left');
  delete from public.conversation_members
   where conversation_id = p_conversation and uid = v_uid;
  select created_by into v_created_by from public.conversations
   where id = p_conversation;
  if v_created_by = v_uid then
    select uid into v_next from public.conversation_members
     where conversation_id = p_conversation
     order by joined_at asc
     limit 1;
    update public.conversations
       set created_by = v_next
     where id = p_conversation;
  end if;
  if public.conv_member_count(p_conversation) = 0 then
    delete from public.conversations where id = p_conversation;
  end if;
  return true;
end $$;
revoke execute on function public.leave_group(uuid) from public;
grant execute on function public.leave_group(uuid)
  to authenticated;

-- Retirar a un miembro (solo el creador).
create or replace function public.remove_group_member(
  p_conversation uuid, p_target uuid)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_created_by uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  select created_by into v_created_by from public.conversations
   where id = p_conversation;
  if v_created_by is null or v_created_by <> v_uid then
    raise exception 'not_creator';
  end if;
  if p_target = v_uid then
    raise exception 'use_leave';
  end if;
  if not exists (select 1 from public.conversation_members
                  where conversation_id = p_conversation
                    and uid = p_target) then
    raise exception 'not_member';
  end if;
  perform public.group_system_msg(
    p_conversation, v_uid, 'removed', p_target);
  delete from public.conversation_members
   where conversation_id = p_conversation and uid = p_target;
  return true;
end $$;
revoke execute on function
  public.remove_group_member(uuid, uuid) from public;
grant execute on function
  public.remove_group_member(uuid, uuid) to authenticated;

-- Renombrar el grupo (solo el creador).
create or replace function public.rename_group(
  p_conversation uuid, p_title text)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_created_by uuid;
  v_title text := nullif(btrim(coalesce(p_title, '')), '');
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  select created_by into v_created_by from public.conversations
   where id = p_conversation;
  if v_created_by is null or v_created_by <> v_uid then
    raise exception 'not_creator';
  end if;
  if v_title is null or length(v_title) > 60 then
    raise exception 'bad_title';
  end if;
  update public.conversations
     set title = v_title
   where id = p_conversation;
  return true;
end $$;
revoke execute on function public.rename_group(uuid, text)
  from public;
grant execute on function public.rename_group(uuid, text)
  to authenticated;

-- Mis invitaciones pendientes, con lo que la tarjeta de la
-- pestaña Privados necesita (el invitado aún no puede leer la
-- conversación ni sus miembros: por eso va por RPC).
create or replace function public.group_my_invites()
returns table (
  invite_id       uuid,
  conversation_id uuid,
  title           text,
  inviter_nickname text,
  member_nicks    text,
  member_count    int,
  created_at      timestamptz
)
language sql stable security definer set search_path = public
as $$
  select gi.id,
         gi.conversation_id,
         c.title,
         p.nickname,
         (select string_agg(nick, ', ')
            from (select pr.nickname as nick
                    from public.conversation_members m
                    join public.profiles pr on pr.uid = m.uid
                   where m.conversation_id = c.id
                   order by m.joined_at
                   limit 4) s),
         public.conv_member_count(c.id),
         gi.created_at
    from public.group_invites gi
    join public.conversations c on c.id = gi.conversation_id
    join public.profiles p on p.uid = gi.invited_by
   where gi.invitee_uid = auth.uid()
     and gi.status = 'pending'
   order by gi.created_at desc;
$$;
revoke execute on function public.group_my_invites() from public;
grant execute on function public.group_my_invites()
  to authenticated;
