-- ============================================================
-- ONEchat · Migración v1.37 · Logros (iconos de recompensa)
-- 2026-12-01 · Pedido de Mario: insignias que se desbloquean
-- automáticamente al cumplir hitos, para identificar y premiar
-- la lealtad. Primer icono: «Miembro Pionero» (Early).
--
-- Piezas:
--  1. achievement_config: interruptor del Early (al cerrarlo,
--     el Pionero deja de otorgarse; queda histórico).
--  2. user_achievements: insignias ganadas (vitrina pública;
--     se escribe SOLO desde evaluate_achievements()).
--  3. user_stats: contadores persistentes por usuario (los
--     mensajes se purgan cada 3 h: sin esto no hay histórico).
--     Se alimenta con triggers al ocurrir cada acción.
--  4. evaluate_achievements(): motor de hitos del usuario
--     actual; otorga lo que falte y devuelve lo NUEVO.
-- La baja de cuenta (purge_user_data) limpia ambas tablas por
-- las FK con ON DELETE CASCADE sobre profiles.
-- ============================================================

-- ---------- 1. Configuración del Early ----------
create table if not exists public.achievement_config (
  id              int primary key check (id = 1),
  early_open      boolean not null default true,
  early_closed_at timestamptz
);
insert into public.achievement_config (id, early_open)
values (1, true)
on conflict (id) do nothing;
alter table public.achievement_config enable row level security;
-- Sin políticas: solo el rol de servicio / SQL del dueño.

-- ---------- 2. Insignias ganadas ----------
create table if not exists public.user_achievements (
  uid             uuid not null references public.profiles(uid)
                  on delete cascade,
  achievement_key text not null,
  unlocked_at     timestamptz not null default now(),
  primary key (uid, achievement_key)
);
alter table public.user_achievements enable row level security;
-- Vitrina pública: cualquiera autenticado puede VER los logros
-- de otro (es su función social). Nadie escribe directo.
create policy ach_select_all on public.user_achievements
  for select to authenticated using (true);
grant select on public.user_achievements to authenticated;

-- ---------- 3. Contadores persistentes ----------
create table if not exists public.user_stats (
  uid                  uuid primary key
                       references public.profiles(uid)
                       on delete cascade,
  messages_sent        int not null default 0,
  connection_days      int not null default 0,
  last_connection_date date,
  countries            jsonb not null default '[]'::jsonb,
  regions              jsonb not null default '[]'::jsonb,
  cine_sessions        int not null default 0,
  nudges_sent          int not null default 0,
  nudges_received      int not null default 0
);
alter table public.user_stats enable row level security;
-- Cada quien ve SOLO sus contadores (el progreso es privado).
create policy stats_select_own on public.user_stats
  for select to authenticated using (auth.uid() = uid);
grant select on public.user_stats to authenticated;

create or replace function public.stats_touch(p_uid uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  insert into public.user_stats (uid) values (p_uid)
  on conflict (uid) do nothing;
end;
$$;

-- ---------- 3a. Mensajes en salas ----------
create or replace function public.stats_on_room_message()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_country text;
  v_cat     text;
begin
  if new.kind <> 'text' then return new; end if;
  perform public.stats_touch(new.sender_uid);
  select country, category into v_country, v_cat
    from public.rooms where id = new.room_id;
  update public.user_stats s set
    messages_sent = s.messages_sent + 1,
    countries = case
      when v_country is not null
       and not (s.countries @> to_jsonb(v_country))
      then s.countries || to_jsonb(v_country) else s.countries end,
    regions = case
      when v_cat in ('latino', 'norteamerica', 'europa')
       and not (s.regions @> to_jsonb(v_cat))
      then s.regions || to_jsonb(v_cat) else s.regions end
  where s.uid = new.sender_uid;
  return new;
end;
$$;
drop trigger if exists trg_stats_room_message on public.room_messages;
create trigger trg_stats_room_message
  after insert on public.room_messages
  for each row execute function public.stats_on_room_message();

-- ---------- 3b. Zumbidos ----------
create or replace function public.stats_on_dm()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_a     uuid;
  v_b     uuid;
  v_other uuid;
begin
  if new.kind <> 'nudge' then return new; end if;
  perform public.stats_touch(new.sender_uid);
  select user_a, user_b into v_a, v_b
    from public.conversations where id = new.conversation_id;
  v_other := case when v_a = new.sender_uid then v_b else v_a end;
  update public.user_stats
     set nudges_sent = nudges_sent + 1
   where uid = new.sender_uid;
  if v_other is not null then
    perform public.stats_touch(v_other);
    update public.user_stats
       set nudges_received = nudges_received + 1
     where uid = v_other;
  end if;
  return new;
end;
$$;
drop trigger if exists trg_stats_dm on public.direct_messages;
create trigger trg_stats_dm
  after insert on public.direct_messages
  for each row execute function public.stats_on_dm();

-- ---------- 3c. Días de conexión ----------
-- connection_log lo escribe la función log-visit en cada
-- entrada. El "día" se corta en hora del Pacífico (referencia
-- de la plataforma).
create or replace function public.stats_on_connection()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_day date := (new.created_at at time zone 'America/Los_Angeles')::date;
begin
  perform public.stats_touch(new.uid);
  update public.user_stats
     set connection_days = connection_days + 1,
         last_connection_date = v_day
   where uid = new.uid
     and (last_connection_date is null
          or last_connection_date < v_day);
  return new;
end;
$$;
drop trigger if exists trg_stats_connection on public.connection_log;
create trigger trg_stats_connection
  after insert on public.connection_log
  for each row execute function public.stats_on_connection();

-- ---------- 3d. Cine juntos ----------
create or replace function public.stats_on_cine()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if old.status = 'invited' and new.status = 'active' then
    perform public.stats_touch(new.host_uid);
    perform public.stats_touch(new.guest_uid);
    update public.user_stats
       set cine_sessions = cine_sessions + 1
     where uid in (new.host_uid, new.guest_uid);
  end if;
  return new;
end;
$$;
drop trigger if exists trg_stats_cine on public.cine_sessions;
create trigger trg_stats_cine
  after update on public.cine_sessions
  for each row execute function public.stats_on_cine();

-- ---------- 4. Motor de hitos ----------
create or replace function public.evaluate_achievements()
returns table (achievement_key text)
language plpgsql security definer set search_path = public
as $$
declare
  v_uid   uuid := auth.uid();
  v_prof  public.profiles%rowtype;
  v_stats public.user_stats%rowtype;
  v_wins  int;
  v_cfg   public.achievement_config%rowtype;
begin
  if v_uid is null then return; end if;
  select * into v_prof from public.profiles where uid = v_uid;
  if not found then return; end if;
  perform public.stats_touch(v_uid);
  select * into v_stats from public.user_stats where uid = v_uid;
  select * into v_cfg from public.achievement_config where id = 1;
  select coalesce(sum(case when user_a = v_uid
                           then a_wins else b_wins end), 0)
    into v_wins
    from public.game_records
   where user_a = v_uid or user_b = v_uid;

  -- Miembro Pionero: perfil creado durante el Early (desde el
  -- 2026-11-23 PT). Si el Early ya cerró, solo cuentan los
  -- creados hasta el cierre.
  if v_prof.created_at >= '2026-11-23T00:00:00-08:00'::timestamptz
     and (coalesce(v_cfg.early_open, true)
          or v_prof.created_at <= v_cfg.early_closed_at)
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'pionero') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'pionero');
    achievement_key := 'pionero'; return next;
  end if;

  -- Primera Generación: entre los 100 primeros registrados.
  if not v_prof.is_guest
     and (select count(*) from public.profiles p2
           where not p2.is_guest
             and p2.created_at < v_prof.created_at) < 100
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'primera_generacion') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'primera_generacion');
    achievement_key := 'primera_generacion'; return next;
  end if;

  -- Constante: 7 días distintos de conexión.
  if v_stats.connection_days >= 7
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'constante') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'constante');
    achievement_key := 'constante'; return next;
  end if;

  -- De la Casa: 30 días distintos de conexión.
  if v_stats.connection_days >= 30
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'de_la_casa') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'de_la_casa');
    achievement_key := 'de_la_casa'; return next;
  end if;

  -- Veterano: 90 días de antigüedad.
  if v_prof.created_at <= now() - interval '90 days'
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'veterano') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'veterano');
    achievement_key := 'veterano'; return next;
  end if;

  -- Rompehielos: primer mensaje en una sala.
  if v_stats.messages_sent >= 1
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'rompehielos') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'rompehielos');
    achievement_key := 'rompehielos'; return next;
  end if;

  -- Conversador: 500 mensajes en salas.
  if v_stats.messages_sent >= 500
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'conversador') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'conversador');
    achievement_key := 'conversador'; return next;
  end if;

  -- Alma de la Sala: 2.500 mensajes en salas.
  if v_stats.messages_sent >= 2500
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'alma_sala') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'alma_sala');
    achievement_key := 'alma_sala'; return next;
  end if;

  -- Viajero: salas de 5 países distintos.
  if jsonb_array_length(v_stats.countries) >= 5
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'viajero') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'viajero');
    achievement_key := 'viajero'; return next;
  end if;

  -- Ciudadano del Mundo: 3 regiones y 10 países.
  if jsonb_array_length(v_stats.regions) >= 3
     and jsonb_array_length(v_stats.countries) >= 10
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'ciudadano_mundo') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'ciudadano_mundo');
    achievement_key := 'ciudadano_mundo'; return next;
  end if;

  -- Con Estilo: foto principal, bio y país.
  if v_prof.photo_url is not null
     and coalesce(v_prof.bio, '') <> ''
     and coalesce(v_prof.country, '') <> ''
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'con_estilo') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'con_estilo');
    achievement_key := 'con_estilo'; return next;
  end if;

  -- Estrella de Galería: las 3 fotos de la Galería.
  if (select count(*) from public.gallery_photos
       where uid = v_uid) >= 3
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'estrella_galeria') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'estrella_galeria');
    achievement_key := 'estrella_galeria'; return next;
  end if;

  -- Primer Gato / Campeón del Gato: victorias en Gato 1 vs 1.
  if v_wins >= 1
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'primer_gato') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'primer_gato');
    achievement_key := 'primer_gato'; return next;
  end if;
  if v_wins >= 25
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'campeon_gato') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'campeon_gato');
    achievement_key := 'campeon_gato'; return next;
  end if;

  -- Cinéfilo: 5 sesiones de Cine juntos.
  if v_stats.cine_sessions >= 5
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'cinefilo') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'cinefilo');
    achievement_key := 'cinefilo'; return next;
  end if;

  -- Anfitrión: dueño (cualquiera de los dos cupos) o moderador
  -- de alguna sala. Se conserva aunque el rol termine, porque
  -- una vez otorgado no se revoca.
  if (exists (select 1 from public.room_members
               where uid = v_uid
                 and role in ('owner', 'moderator')
                 and banned_at is null)
      or exists (select 1 from public.rooms
                  where owner_uid = v_uid or owner2_uid = v_uid))
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'anfitrion') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'anfitrion');
    achievement_key := 'anfitrion'; return next;
  end if;

  -- Guardián: un reporte propio revisado y resuelto.
  if exists (select 1 from public.reports_center
              where reporter_uid = v_uid and status = 'resolved')
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'guardian') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'guardian');
    achievement_key := 'guardian'; return next;
  end if;

  -- Zumbador: primer zumbido enviado o recibido.
  if (v_stats.nudges_sent >= 1 or v_stats.nudges_received >= 1)
     and not exists (select 1 from public.user_achievements ua
                      where ua.uid = v_uid
                        and ua.achievement_key = 'zumbador') then
    insert into public.user_achievements (uid, achievement_key)
    values (v_uid, 'zumbador');
    achievement_key := 'zumbador'; return next;
  end if;

  return;
end;
$$;
grant execute on function public.evaluate_achievements()
  to authenticated;
