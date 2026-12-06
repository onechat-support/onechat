-- ONEchat · Migración v1.43 — Sistema anti-spam de salas
-- (directiva de Mario, 2026-12-05; diseño en
-- docs/SISTEMA-ANTISPAM.md).
--
-- · La sala Ayuda queda FUERA del sistema (terreno del Staff):
--   ninguna regla de este archivo se aplica en ella.
-- · Exentos en todas las salas: dueño y Staff (global_role) y los
--   uid de Nova, UNO e Ingeniería.
-- · Ráfaga: 5 mensajes en 15 s → silencio de 1 minuto
--   (room_members.muted_until, la infraestructura de moderación
--   de la v1.7) + aviso del sistema «mod:spam» en la sala +
--   notificación al autor + aviso al equipo.
-- · Tope de 500 caracteres por mensaje (excepción
--   ANTISPAM_TOO_LONG; el mensaje no se publica).
-- · Datos de identificación → envío anulado (excepción
--   ANTISPAM_ID_DATA): teléfonos (corridas de ≥9 dígitos), SSN,
--   RUT con dígito verificador válido (módulo 11) y DNI español
--   con letra válida.
-- · La guarda de enlaces (link_guard, v1.22/v1.40) gana las
--   mismas exenciones nuevas: Ayuda y los tres uid del equipo.
-- Solo salas (room_messages); los privados no se tocan.

-- ---------- Exenciones ----------
create or replace function public.antispam_exempt(
  p_room uuid, p_uid uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select
    p_room = 'a755b610-5c1f-4d35-92a5-0f9625962159'::uuid  -- Ayuda
    or p_uid in (
      '843eb0a7-2918-4b2b-b74a-0d3d742d87af',  -- Nova
      'f8b3165e-193a-41ad-b6eb-bc358691b780',  -- UNO
      'a6b09145-d761-49d6-9db5-3df586c36f6f')  -- Ingeniería
    or exists (select 1 from public.profiles pr
               where pr.uid = p_uid
                 and pr.global_role in ('staff', 'owner'));
$$;

-- ---------- Validadores de identificación ----------
-- Dígito verificador del RUT chileno (módulo 11).
create or replace function public.rut_dv_ok(
  p_digits text, p_dv text)
returns boolean
language plpgsql immutable
as $$
declare
  v_sum int := 0;
  v_mult int := 2;
  v_i int;
  v_calc int;
  v_expected text;
begin
  if p_digits !~ '^\d{7,8}$' then return false; end if;
  for v_i in reverse length(p_digits)..1 loop
    v_sum := v_sum + substr(p_digits, v_i, 1)::int * v_mult;
    v_mult := case when v_mult = 7 then 2 else v_mult + 1 end;
  end loop;
  v_calc := 11 - (v_sum % 11);
  v_expected := case when v_calc = 11 then '0'
                     when v_calc = 10 then 'K'
                     else v_calc::text end;
  return upper(p_dv) = v_expected;
end $$;

-- ¿El texto contiene un teléfono, SSN, RUT o DNI?
create or replace function public.contains_id_data(p_body text)
returns boolean
language plpgsql immutable
as $$
declare
  v_match text;
  v_digits text;
begin
  -- SSN estadounidense con guiones: 123-45-6789.
  if p_body ~ '\d{3}-\d{2}-\d{4}' then return true; end if;

  -- RUT con puntos: 12.345.678-9 (se valida el dígito).
  for v_match in
    select (regexp_matches(p_body,
            '\d{1,2}\.\d{3}\.\d{3}-[0-9kK]', 'g'))[1]
  loop
    v_digits := replace(split_part(v_match, '-', 1), '.', '');
    if public.rut_dv_ok(v_digits, right(v_match, 1)) then
      return true;
    end if;
  end loop;

  -- RUT sin puntos: 12345678-9 (se valida el dígito).
  for v_match in
    select (regexp_matches(p_body,
            '\m\d{7,8}-[0-9kK]\M', 'g'))[1]
  loop
    v_digits := split_part(v_match, '-', 1);
    if public.rut_dv_ok(v_digits, right(v_match, 1)) then
      return true;
    end if;
  end loop;

  -- DNI español: 8 dígitos + letra de control válida.
  for v_match in
    select (regexp_matches(p_body,
            '\m\d{8}[A-Za-z]\M', 'g'))[1]
  loop
    v_digits := left(v_match, 8);
    if substr('TRWAGMYFPDXBNJZSQVHLCKE',
              (v_digits::bigint % 23)::int + 1, 1) = upper(right(v_match, 1))
    then
      return true;
    end if;
  end loop;

  -- Corrida genérica de dígitos (teléfonos con o sin +, con
  -- espacios, puntos, guiones o paréntesis; tarjetas; SSN sin
  -- guiones): 9 o más dígitos seguidos = dato personal.
  for v_match in
    select (regexp_matches(p_body,
            '\+?\(?\d[\d .()\-]{6,}\d', 'g'))[1]
  loop
    v_digits := regexp_replace(v_match, '\D', '', 'g');
    if length(v_digits) >= 9 then return true; end if;
  end loop;

  return false;
end $$;

-- ---------- Guarda dura: caracteres e identificación ----------
create or replace function public.antispam_guard()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if NEW.kind <> 'text' then return NEW; end if;
  if public.antispam_exempt(NEW.room_id, NEW.sender_uid) then
    return NEW;
  end if;
  if char_length(NEW.body) > 500 then
    raise exception 'ANTISPAM_TOO_LONG' using errcode = 'P0001';
  end if;
  if public.contains_id_data(NEW.body) then
    raise exception 'ANTISPAM_ID_DATA' using errcode = 'P0001';
  end if;
  return NEW;
end $$;
drop trigger if exists trg_antispam_guard on public.room_messages;
create trigger trg_antispam_guard
  before insert on public.room_messages
  for each row execute function public.antispam_guard();

-- ---------- Ráfaga: silencio de 1 minuto ----------
create or replace function public.antispam_burst()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_count int;
  v_room_name text;
  v_nick text;
begin
  if NEW.kind <> 'text' then return NEW; end if;
  if public.antispam_exempt(NEW.room_id, NEW.sender_uid) then
    return NEW;
  end if;
  select count(*) into v_count
    from public.room_messages
   where room_id = NEW.room_id
     and sender_uid = NEW.sender_uid
     and kind = 'text'
     and created_at > now() - interval '15 seconds';
  if v_count < 5 then return NEW; end if;
  -- Si ya está silenciado no se repite el aviso (la política de
  -- la tabla bloquea sus mensajes mientras dure el silencio).
  if exists (select 1 from public.room_members m
             where m.room_id = NEW.room_id
               and m.uid = NEW.sender_uid
               and m.muted_until > now()) then
    return NEW;
  end if;

  insert into public.room_members (room_id, uid, muted_until)
  values (NEW.room_id, NEW.sender_uid, now() + interval '1 minute')
  on conflict (room_id, uid) do update
    set muted_until = excluded.muted_until;

  select name into v_room_name from public.rooms
   where id = NEW.room_id;
  select nickname into v_nick from public.profiles
   where uid = NEW.sender_uid;

  -- La nota de advertencia en la sala (sin nick, como las demás
  -- sanciones del sistema): la app la muestra como «No escribas
  -- tan rápido: silencio de 1 minuto por inundar la sala».
  insert into public.room_messages (room_id, sender_uid, kind, body)
  values (NEW.room_id, null, 'system', 'mod:spam');

  insert into public.notifications (uid, kind, payload)
  values (NEW.sender_uid, 'system', jsonb_build_object(
    'code', 'antispam_mute',
    'room_name', v_room_name,
    'minutes', 1));

  perform public.notify_moderation(NEW.room_id, jsonb_build_object(
    'action', 'auto_mute_spam',
    'room_id', NEW.room_id,
    'room_name', v_room_name,
    'target_nickname', v_nick,
    'minutes', 1));

  return NEW;
end $$;
drop trigger if exists trg_antispam_burst on public.room_messages;
create trigger trg_antispam_burst
  after insert on public.room_messages
  for each row execute function public.antispam_burst();

-- ---------- Guarda de enlaces: mismas exenciones nuevas ----------
-- Cuerpo idéntico a la v1.40, con dos controles nuevos al inicio:
-- la sala Ayuda queda fuera y los uid de Nova, UNO e Ingeniería
-- quedan exentos (terreno y equipo del Staff).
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
  -- v1.43: Ayuda y el equipo (Nova, UNO, Ingeniería) exentos.
  if NEW.room_id = 'a755b610-5c1f-4d35-92a5-0f9625962159' then
    return NEW;
  end if;
  if NEW.sender_uid in ('843eb0a7-2918-4b2b-b74a-0d3d742d87af',
                        'f8b3165e-193a-41ad-b6eb-bc358691b780',
                        'a6b09145-d761-49d6-9db5-3df586c36f6f') then
    return NEW;
  end if;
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
