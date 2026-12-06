-- ONEchat · Migración v1.42 — Nova Fase B (memoria por usuario)
-- + latencia por evento (pedido de Mario, 2026-12-05)
--
-- Dos piezas:
--  1) agent_user_memory: la ficha viva de cada persona que habla
--     con Nova en Ayuda (primera vez, interacciones, temas
--     preguntados, última visita). Solo datos públicos del chat;
--     sin nombres reales ni datos fuera de ONEchat. Nova la lee
--     para reconocer y retomar temas, y la actualiza en cada
--     interacción. RLS activa, sin políticas públicas: solo el
--     service_role (la función host-ai) la toca.
--  2) Latencia por evento: un trigger en room_messages invoca
--     host-ai por HTTP (pg_net) al instante cuando entra un
--     mensaje humano en la sala Ayuda, en vez de esperar la
--     pasada del cron de 1 minuto. El cron QUEDA como red de
--     seguridad (barre pendientes y topes transitorios; la
--     pasada de la función es idempotente por cursor y por
--     reclamos en bot_actions). Mismo patrón de invocación de
--     la v1.39 (clave publishable, pública por diseño).

create table if not exists public.agent_user_memory (
  uid uuid primary key,
  nickname text not null,
  first_seen_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  interactions integer not null default 0,
  topics jsonb not null default '[]'::jsonb,
  last_topic text,
  updated_at timestamptz not null default now()
);

alter table public.agent_user_memory enable row level security;

grant select, insert, update, delete
  on public.agent_user_memory to service_role;

-- ---------- Invocación por evento ----------
create or replace function public.notify_host_ai()
returns trigger
language plpgsql
security definer
set search_path = public, net, extensions
as $$
begin
  -- Solo mensajes de texto de personas en la sala Ayuda.
  if new.room_id = 'a755b610-5c1f-4d35-92a5-0f9625962159'::uuid
     and new.kind = 'text'
     and new.sender_uid not in (
       '843eb0a7-2918-4b2b-b74a-0d3d742d87af',  -- Nova
       'f8b3165e-193a-41ad-b6eb-bc358691b780'   -- UNO
     ) then
    perform net.http_post(
      url := 'https://jsdyoqmgdkqlkucebjmt.supabase.co/functions/v1/host-ai',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'Authorization', 'Bearer sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-',
        'apikey', 'sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-'
      ),
      body := '{}'::jsonb
    );
  end if;
  return new;
end;
$$;

drop trigger if exists trg_notify_host_ai on public.room_messages;
create trigger trg_notify_host_ai
  after insert on public.room_messages
  for each row execute function public.notify_host_ai();

-- Apagado de la vía por evento (el cron sigue):
--   drop trigger trg_notify_host_ai on public.room_messages;
