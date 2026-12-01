-- ONEchat · Migración v1.31 — Bot anfitrión UNO (Fase 1)
-- (pedido de Mario, 2026-11-30)
--
-- UNO es el bot anfitrión VISIBLE del chat: saluda a los
-- perfiles nuevos en General y Ayuda, responde comandos con
-- «!» y lanza rompehielos cuando la General queda en silencio.
-- Se identifica siempre como bot, nunca sanciona y su volumen
-- está limitado por diseño. Centinel (v1.18) no cambia: sigue
-- silencioso y también analiza los mensajes de UNO.
--
-- Piezas:
--  1) bot_state: configuración y estado del motor (clave/valor).
--     Sin políticas RLS: solo el rol de servicio (la Edge
--     Function host-bot) lo lee y lo escribe.
--  2) bot_greetings: registro de bienvenidas ya dadas (una
--     por usuario, para siempre).
--  3) bot_actions: bitácora de respuestas a comandos, con el
--     mensaje que las disparó como único: hace idempotente
--     cada pasada del motor (sin respuestas duplicadas).
--  4) pg_cron cada 1 minuto invocando la Edge Function
--     host-bot por HTTP (pg_net), con la clave publishable
--     (pública por diseño; la función se despliega con
--     «Verify JWT» activado y además respeta enabled=false
--     como apagado total).

create table if not exists public.bot_state (
  key        text primary key,
  value      jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.bot_state enable row level security;
-- Sin políticas a propósito: acceso solo vía service role.

create table if not exists public.bot_greetings (
  uid        uuid primary key references public.profiles(uid) on delete cascade,
  room_id    uuid references public.rooms(id) on delete set null,
  greeted_at timestamptz not null default now()
);
alter table public.bot_greetings enable row level security;

create table if not exists public.bot_actions (
  id             bigint generated always as identity primary key,
  kind           text not null,              -- 'command' | 'welcome' | 'icebreaker'
  ref_message_id bigint unique,              -- mensaje que lo disparó (comandos)
  room_id        uuid references public.rooms(id) on delete set null,
  uid            uuid,                       -- usuario atendido, si aplica
  created_at     timestamptz not null default now()
);
alter table public.bot_actions enable row level security;

-- ---------- Estado inicial ----------
-- Salas Fase 1: General (114ce777-8169-45dc-8697-97af3571aadc)
-- y Ayuda (a755b610-5c1f-4d35-92a5-0f9625962159).
-- skip_uids: PruebaZeth (cuenta del equipo alfa) — UNO jamás le
-- responde ni se responde a sí mismo (su propio uid va aparte).
insert into public.bot_state (key, value) values
  ('config', jsonb_build_object(
     'enabled', true,
     'bot_uid', 'f8b3165e-193a-41ad-b6eb-bc358691b780',
     'bot_nickname', 'UNO',
     'rooms', jsonb_build_array(
        '114ce777-8169-45dc-8697-97af3571aadc',
        'a755b610-5c1f-4d35-92a5-0f9625962159'),
     'general_room_id', '114ce777-8169-45dc-8697-97af3571aadc',
     'ayuda_room_id',   'a755b610-5c1f-4d35-92a5-0f9625962159',
     'skip_uids', jsonb_build_array(
        '3d25d09a-e1b8-4462-9e89-ef3fc2b8c9b3')
   )),
  ('icebreaker', jsonb_build_object('last_at', null, 'index', 0))
on conflict (key) do nothing;

-- El cursor arranca en el último mensaje existente: el bot no
-- reacciona a mensajes anteriores a su nacimiento.
insert into public.bot_state (key, value)
values ('cursor', jsonb_build_object(
  'last_id', (select coalesce(max(id), 0) from public.room_messages)))
on conflict (key) do nothing;

-- ---------- Invocación cada 1 minuto ----------
create extension if not exists pg_net;

do $$
begin
  perform cron.unschedule('host-bot-1min');
exception when others then
  null;  -- aún no existía
end $$;

select cron.schedule(
  'host-bot-1min',
  '* * * * *',
  $$
  select net.http_post(
    url := 'https://jsdyoqmgdkqlkucebjmt.supabase.co/functions/v1/host-bot',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-',
      'apikey', 'sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-'
    ),
    body := '{}'::jsonb
  );
  $$
);

-- Apagado de emergencia (desde el editor SQL):
--   update public.bot_state
--   set value = value || '{"enabled": false}'::jsonb, updated_at = now()
--   where key = 'config';
