-- ONEchat · Migración v1.50 — Memoria FIJA por usuario (Nova)
-- Pedido de Mario (2026-12-07): «actualiza a Nova para que siempre
-- me recuerde» — que Nova tenga presente SIEMPRE un conjunto de
-- hechos de la persona, sin que la rotación de temas de la Fase B
-- (v1.42, máximo 5 temas recientes) los termine borrando.
--
-- Diseño:
--  1) Columna aditiva `pinned_topics` (jsonb, arreglo de textos)
--     en agent_user_memory. La escribe SOLO el dueño/administración
--     por SQL (service_role); Nova la lee en cada respuesta y la
--     inyecta como bloque fijo en su memoria personal del usuario.
--     touchMemory NO la incluye en su upsert: los fijados sobreviven
--     a la rotación por construcción.
--  2) Contenido: SOLO vida pública dentro del chat (reglas 1 y 3
--     de Mario): jamás nombres reales ni datos de fuera de ONEchat.
--  3) Carga inicial: la ficha de Zeeth aprobada por Mario el
--     2026-12-07 (5 temas). El upsert conserva primera visita,
--     interacciones y temas rotativos: solo fija los pinned.
--
-- Respaldo previo: backups/2026-12-07-pre-v1.50/ (despliegue 23).
-- Reversa: alter table public.agent_user_memory
--            drop column pinned_topics;
--          + redesplegar el código del respaldo.

alter table public.agent_user_memory
  add column if not exists pinned_topics jsonb not null default '[]'::jsonb;

comment on column public.agent_user_memory.pinned_topics is
  'Memoria fija (v1.50): hechos permanentes de la persona, definidos por el dueño. Nova los recuerda siempre; la rotación de topics no los toca. Solo vida pública del chat.';

-- ---------- Carga inicial: ficha fija de Zeeth ----------
insert into public.agent_user_memory (uid, nickname, pinned_topics)
values (
  '0a2c093a-59c5-42db-bb59-5c845b6b34f2',
  'Zeeth',
  '[
    "Dueño de ONEchat (Zeeth), creador de la plataforma",
    "Sarcasmo con cariño y humor, su estilo en el chat",
    "ONEchat y Nibishi Labs, sus proyectos",
    "Folios de Nova, los revisa en el Panel de control",
    "Miembro Pionero del Early, salas estilo MSN/IRC"
  ]'::jsonb
)
on conflict (uid) do update
  set pinned_topics = excluded.pinned_topics;
