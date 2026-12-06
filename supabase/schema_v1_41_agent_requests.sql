-- ONEchat · Migración v1.41 — agent_requests: solicitudes e
-- interesados que registra Nova (Fase A del plan de evolución,
-- docs/PLAN-EVOLUCION-NOVA.md; orden de Mario, 2026-12-05).
--
-- Cuando alguien pide algo que Nova no ejecuta directamente
-- (ser dueño de una sala, una revisión de otra sala) o muestra
-- interés comercial en la empresa, Nova deja de derivar en
-- vacío: registra la solicitud aquí y responde con un folio
-- (el id) que el dueño y el Staff pueden seguir.
--
--   kind: 'lead' (interesado comercial) | 'room_owner'
--         (petición de dueño de sala) | 'review' (revisión
--         pedida de otra sala) | 'other'
--   status: 'pending' | 'done' | 'rejected'
--
-- Acceso SOLO por el rol de servicio (Nova escribe y lee con
-- service_role desde la Edge Function host-ai): RLS activa y
-- sin políticas para anon/authenticated — ningún cliente de la
-- app puede leer ni escribir esta tabla. Los datos son los del
-- chat público (nick y el texto de la solicitud), nada privado.

create table if not exists public.agent_requests (
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('lead', 'room_owner', 'review', 'other')),
  uid uuid,
  nickname text,
  detail text,
  status text not null default 'pending'
    check (status in ('pending', 'done', 'rejected')),
  resolved_by text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.agent_requests enable row level security;

grant select, insert, update on public.agent_requests to service_role;
grant usage, select on sequence public.agent_requests_id_seq to service_role;

create index if not exists agent_requests_status_idx
  on public.agent_requests (status, created_at desc);
