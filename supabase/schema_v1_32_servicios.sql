-- ONEchat · Migración v1.32 — Estado de servicios
-- (pedido de Mario, 2026-11-30)
--
-- Panel «Estado de servicios» DENTRO del Dashboard global
-- (solo Staff/dueño, pestaña Status): lista los servicios
-- primordiales con su estado en línea (online / error /
-- unknown), la hora de la última comprobación y un detalle.
-- Nace de dos incidentes del 2026-11-30: el registro por
-- correo estuvo caído 3 días sin que nadie lo notara (la
-- plantilla de confirmación estaba truncada) y el bot UNO
-- quedó mudo ante !app por el filtro anti-enlaces. Este
-- panel existe para que eso se vea el mismo día.
--
-- Piezas:
--  1) service_checks: bitácora de comprobaciones que escribe
--     la Edge Function health-check (service role). Sin
--     políticas RLS: la lectura va SOLO por el RPC.
--  2) dashboard_services(): RPC security definer con el
--     mismo patrón de permisos de dashboard_global() (v1.29):
--     {'error':'forbidden'} si no es staff/owner global.
--     Devuelve la ÚLTIMA fila de service_checks por servicio
--     MÁS comprobaciones vivas calculadas desde el catálogo
--     en la propia RPC (triggers de Centinel y del filtro
--     anti-enlaces, trabajos pg_cron activos y el pulso de
--     registros de auth.users).
--  3) pg_cron 'health-check-15min': invoca health-check
--     cada 15 minutos por pg_net con la clave publishable
--     (mismo patrón que 'host-bot-1min' de v1.31).
--
-- Idempotente: se puede ejecutar más de una vez sin daño.

create table if not exists public.service_checks (
  id         bigint generated always as identity primary key,
  service    text not null,            -- 'auth' | 'website' | 'bot_uno' | 'email_signup'
  status     text not null
             check (status in ('online', 'error', 'unknown')),
  detail     text,
  checked_at timestamptz not null default now()
);
alter table public.service_checks enable row level security;
-- Sin políticas a propósito: escribe solo la función
-- health-check con rol de servicio; la lectura va por el RPC.

create index if not exists service_checks_service_time_idx
  on public.service_checks (service, checked_at desc);

-- ---------- RPC del panel de servicios ----------
create or replace function public.dashboard_services()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_items jsonb;
begin
  if v_uid is null or not public.is_global_staff(v_uid) then
    return jsonb_build_object('error', 'forbidden');
  end if;

  with stored as (
    -- Última comprobación registrada por servicio.
    select distinct on (sc.service)
           sc.service, sc.status, sc.detail, sc.checked_at
      from public.service_checks sc
     order by sc.service, sc.checked_at desc, sc.id desc
  ),
  live as (
    -- Comprobaciones vivas desde el catálogo del sistema.
    select 'centinel'::text as service,
           case when exists (
             select 1 from pg_trigger tr
              where tr.tgname = 'trg_safety_room'
                and tr.tgrelid = 'public.room_messages'::regclass
                and not tr.tgisinternal
           ) then 'online' else 'error' end as status,
           case when exists (
             select 1 from pg_trigger tr
              where tr.tgname = 'trg_safety_room'
                and tr.tgrelid = 'public.room_messages'::regclass
                and not tr.tgisinternal
           ) then 'Trigger trg_safety_room activo en room_messages'
             else 'FALTA el trigger trg_safety_room en room_messages'
           end as detail,
           now() as checked_at
    union all
    select 'link_guard',
           case when exists (
             select 1 from pg_trigger tr
              where tr.tgname = 'trg_link_guard'
                and tr.tgrelid = 'public.room_messages'::regclass
                and not tr.tgisinternal
           ) then 'online' else 'error' end,
           case when exists (
             select 1 from pg_trigger tr
              where tr.tgname = 'trg_link_guard'
                and tr.tgrelid = 'public.room_messages'::regclass
                and not tr.tgisinternal
           ) then 'Trigger trg_link_guard activo en room_messages'
             else 'FALTA el trigger trg_link_guard en room_messages'
           end,
           now()
    union all
    select 'cron_host_bot',
           case when exists (
             select 1 from cron.job j
              where j.jobname = 'host-bot-1min' and j.active
           ) then 'online' else 'error' end,
           case when exists (
             select 1 from cron.job j
              where j.jobname = 'host-bot-1min' and j.active
           ) then 'Trabajo pg_cron host-bot-1min activo (cada 1 min)'
             else 'El trabajo pg_cron host-bot-1min no está activo'
           end,
           now()
    union all
    select 'cron_purge',
           case when exists (
             select 1 from cron.job j
              where j.jobname = 'onechat-purge-messages-3h' and j.active
           ) then 'online' else 'error' end,
           case when exists (
             select 1 from cron.job j
              where j.jobname = 'onechat-purge-messages-3h' and j.active
           ) then 'Trabajo pg_cron onechat-purge-messages-3h activo (cada 3 h)'
             else 'El trabajo pg_cron onechat-purge-messages-3h no está activo'
           end,
           now()
    union all
    select 'database',
           case when (select max(u.email_confirmed_at) from auth.users u)
                     is not null
                then 'online' else 'unknown' end,
           'Último registro confirmado: ' ||
             coalesce(to_char(
               (select max(u.email_confirmed_at) from auth.users u)
                 at time zone 'America/Los_Angeles',
               'DD-MM HH24:MI'), 'sin datos') ||
           ' · última cuenta creada: ' ||
             coalesce(to_char(
               (select max(u.created_at) from auth.users u)
                 at time zone 'America/Los_Angeles',
               'DD-MM HH24:MI'), 'sin datos'),
           now()
  ),
  all_items as (
    select service, status, detail, checked_at from stored
    union all
    select service, status, detail, checked_at from live
  )
  select coalesce(jsonb_agg(
           jsonb_build_object(
             'service', a.service,
             'status', a.status,
             'detail', a.detail,
             'checked_at', a.checked_at
           ) order by a.service), '[]'::jsonb)
    into v_items
    from all_items a;

  return jsonb_build_object('services', v_items);
end;
$$;
grant execute on function public.dashboard_services() to authenticated;

-- ---------- Invocación de health-check cada 15 minutos ----------
create extension if not exists pg_net;

do $$
begin
  perform cron.unschedule('health-check-15min');
exception when others then
  null;  -- aún no existía
end $$;

select cron.schedule(
  'health-check-15min',
  '*/15 * * * *',
  $$
  select net.http_post(
    url := 'https://jsdyoqmgdkqlkucebjmt.supabase.co/functions/v1/health-check',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-',
      'apikey', 'sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-'
    ),
    body := '{}'::jsonb
  );
  $$
);
