-- ONEchat — Migración v1.46: brechas de conocimiento de Nova
-- (Fase C del plan de evolución, docs/PLAN-EVOLUCION-NOVA.md;
-- decisión de Mario del 2026-12-05).
--
-- Tabla agent_knowledge_gaps: cada pregunta que Nova no supo
-- responder (su salida fue la derivación al Staff) queda
-- registrada con su tema, para el reporte de brechas que el
-- dueño y el Staff le piden a Nova («¿qué no supiste responder
-- esta semana?»). El conocimiento nuevo entra a la base solo
-- con aprobación de Mario: Nova aprende de preguntas reales,
-- no de suposiciones.
--
-- Sin políticas públicas: escribe y lee solo el rol de servicio
-- (host-ai). La v1.45 queda reservada para la liberación de
-- Cine juntos.

create table if not exists public.agent_knowledge_gaps (
  id bigint generated always as identity primary key,
  uid uuid,
  nickname text,
  question text not null,
  topic text,
  created_at timestamptz not null default now()
);

alter table public.agent_knowledge_gaps enable row level security;

create index if not exists agent_gaps_time
  on public.agent_knowledge_gaps (created_at desc);
