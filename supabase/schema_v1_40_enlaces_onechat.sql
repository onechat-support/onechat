-- ONEchat · Migración v1.40 — La guarda de enlaces permite
-- getonechat.com, con la misma regla que exime a YouTube
-- (pedido de Mario, 2026-12-04: «puedes poner los links que
-- se están bloqueando en el bot y la IA con una regla para
-- que sean permitidos tal y como se hace con YouTube»).
--
-- Problema: la guarda de enlaces (trg_link_guard, v1.22)
-- bloquea todo enlace que no sea de YouTube publicado por
-- cuentas sin rol staff/owner, y también alcanza a los bots:
-- silenció a Nova 5 minutos por responder
-- https://getonechat.com/descargar.html, y la respuesta
-- «!app» de UNO (host-bot) lleva la misma URL y sufriría el
-- mismo bloqueo. Hasta hoy Nova esquivaba la guarda
-- escribiendo las direcciones oficiales como texto plano.
--
-- Qué hace esta migración: redefine link_guard() con el
-- MISMO cuerpo de la v1.22 y un único cambio en la lista de
-- dominios permitidos — junto a YouTube entra el dominio
-- oficial de la casa:
--   · youtube.com y subdominios (%.youtube.com), youtu.be
--     (sin cambios, regla vigente desde la v1.22);
--   · getonechat.com y subdominios (%.getonechat.com)
--     (NUEVO: espejo fiel de la regla de YouTube).
-- El matching es el mismo de siempre: la guarda extrae el
-- host del enlace, lo pasa a minúsculas y le quita el
-- prefijo «www.», el camino, la query, el fragmento y el
-- puerto antes de comparar — así que www.getonechat.com
-- entra por la igualdad y cualquier subdominio (p. ej.
-- blog.getonechat.com) por el comodín. NO se abre ningún
-- otro dominio y el resto del comportamiento queda intacto:
-- roles staff/owner exentos, registro de infracción,
-- escalera de silencios (5/30/120/1440 min), avisos al
-- equipo y al autor, y el aviso «mod:mute» en la sala.
--
-- Con esto, los bots vuelven a publicar las direcciones
-- oficiales completas (Nova con su KB restaurada en
-- host-ai, UNO con su «!app» sin tocar host-bot) y la deuda
-- registrada en docs/BOT-IA-NOVA.md queda resuelta por la
-- vía de dominio, no por texto plano ni por uid.
--
-- Centinel (v1.18/v1.19) no cambia: sigue analizando todos
-- los mensajes, también los de los bots.

create or replace function public.link_guard()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_role text;
  v_nick text;
  v_match text;
  v_host text;
  v_bad boolean := false;
  v_count int;
  v_minutes int;
  v_room_name text;
begin
  if NEW.kind <> 'text' then return NEW; end if;
  select global_role, nickname into v_role, v_nick
    from public.profiles where uid = NEW.sender_uid;
  if v_role in ('staff', 'owner') then return NEW; end if;

  for v_match in
    select (regexp_matches(NEW.body,
            '(https?://[^\s]+|www\.[^\s]+)', 'gi'))[1]
  loop
    v_host := lower(regexp_replace(v_match, '^https?://', ''));
    v_host := regexp_replace(v_host, '^www\.', '');
    v_host := split_part(v_host, '/', 1);
    v_host := split_part(v_host, '?', 1);
    v_host := split_part(v_host, '#', 1);
    v_host := split_part(v_host, ':', 1);
    if v_host = 'youtu.be' or v_host = 'youtube.com'
       or v_host like '%.youtube.com'
       or v_host = 'getonechat.com'
       or v_host like '%.getonechat.com' then
      -- enlace permitido: YouTube (v1.22) o el dominio
      -- oficial de ONEchat (v1.40)
      null;
    else
      v_bad := true;
      exit;
    end if;
  end loop;
  if not v_bad then return NEW; end if;

  insert into public.link_infractions (room_id, uid)
  values (NEW.room_id, NEW.sender_uid);
  select count(*) into v_count
    from public.link_infractions
   where room_id = NEW.room_id and uid = NEW.sender_uid;
  v_minutes := case when v_count <= 1 then 5
                    when v_count = 2 then 30
                    when v_count = 3 then 120
                    else 1440 end;

  insert into public.room_members (room_id, uid, muted_until)
  values (NEW.room_id, NEW.sender_uid,
          now() + (v_minutes || ' minutes')::interval)
  on conflict (room_id, uid) do update
    set muted_until = case
          when public.room_members.muted_until is not null
           and public.room_members.muted_until > excluded.muted_until
          then public.room_members.muted_until
          else excluded.muted_until end;

  select name into v_room_name from public.rooms where id = NEW.room_id;

  perform public.notify_moderation(NEW.room_id, jsonb_build_object(
    'action', 'auto_mute_link',
    'room_id', NEW.room_id,
    'room_name', v_room_name,
    'target_nickname', v_nick,
    'minutes', v_minutes,
    'infractions', v_count));

  insert into public.notifications (uid, kind, payload)
  values (NEW.sender_uid, 'system', jsonb_build_object(
    'code', 'link_blocked',
    'room_name', v_room_name,
    'minutes', v_minutes,
    'infractions', v_count));

  insert into public.room_messages (room_id, sender_uid, kind, body)
  values (NEW.room_id, null, 'system', 'mod:mute');

  return null;  -- el mensaje NO se publica
end $$;
drop trigger if exists trg_link_guard on public.room_messages;
create trigger trg_link_guard
  before insert on public.room_messages
  for each row execute function public.link_guard();
