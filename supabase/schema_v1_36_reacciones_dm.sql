-- ONEchat — Migración v1.36: reacciones en los diálogos privados
-- (DM), estilo WhatsApp/Facebook. Solo privados por ahora; las
-- salas quedan fuera de esta migración.
--
-- Modelo: una fila por (mensaje, usuario) — cada participante
-- tiene COMO MÁXIMO una reacción por mensaje. Tocar la misma
-- reacción la quita; tocar otra la cambia (upsert sobre la
-- unique). Las reacciones viven y mueren con el mensaje: la
-- purga de 3 h borra los direct_messages y el ON DELETE CASCADE
-- se lleva sus reacciones; borrar la cuenta (purge_user_data)
-- también, por la FK de uid contra profiles.
--
-- Quién es «participante»: uno de los dos miembros de la
-- conversación dueña del mensaje (conversations.user_a/user_b),
-- el mismo criterio de dm_only_participants. Nadie más puede
-- ver, poner o quitar reacciones.

create table public.dm_reactions (
  id         bigint generated always as identity primary key,
  message_id bigint not null
             references public.direct_messages(id) on delete cascade,
  uid        uuid not null
             references public.profiles(uid) on delete cascade,
  emoji      text not null
             check (emoji in ('👍','❤️','😂','😮','😢','😡')),
  created_at timestamptz not null default now(),
  unique (message_id, uid)
);
create index dm_reactions_message on public.dm_reactions (message_id);

alter table public.dm_reactions enable row level security;

-- Lectura: solo los dos participantes de la conversación.
create policy dm_reactions_select_participants on public.dm_reactions
  for select using (
    exists (select 1 from public.direct_messages dm
              join public.conversations c on c.id = dm.conversation_id
             where dm.id = message_id
               and (c.user_a = auth.uid() or c.user_b = auth.uid()))
  );

-- Alta: solo mi propia reacción y solo si participo.
create policy dm_reactions_insert_own on public.dm_reactions
  for insert with check (
    auth.uid() = uid
    and exists (select 1 from public.direct_messages dm
                  join public.conversations c on c.id = dm.conversation_id
                 where dm.id = message_id
                   and (c.user_a = auth.uid() or c.user_b = auth.uid()))
  );

-- Cambio de reacción (la app usa upsert sobre (message_id, uid),
-- que en Postgres es INSERT ... ON CONFLICT DO UPDATE: necesita
-- también política de UPDATE sobre mi propia fila).
create policy dm_reactions_update_own on public.dm_reactions
  for update using (
    auth.uid() = uid
    and exists (select 1 from public.direct_messages dm
                  join public.conversations c on c.id = dm.conversation_id
                 where dm.id = message_id
                   and (c.user_a = auth.uid() or c.user_b = auth.uid()))
  ) with check (
    auth.uid() = uid
    and exists (select 1 from public.direct_messages dm
                  join public.conversations c on c.id = dm.conversation_id
                 where dm.id = message_id
                   and (c.user_a = auth.uid() or c.user_b = auth.uid()))
  );

-- Baja: solo mi propia fila.
create policy dm_reactions_delete_own on public.dm_reactions
  for delete using (auth.uid() = uid);

-- Permisos de API (la v1.1 ya dejó default privileges para
-- tablas futuras; se repite explícito por claridad).
grant select, insert, update, delete on public.dm_reactions
  to authenticated;

-- Tiempo real: ambos participantes ven las reacciones en vivo.
-- Protegido por si la tabla ya estuviera en la publicación.
do $$
begin
  if not exists (select 1 from pg_publication_tables
                  where pubname = 'supabase_realtime'
                    and schemaname = 'public'
                    and tablename = 'dm_reactions') then
    alter publication supabase_realtime add table public.dm_reactions;
  end if;
end $$;
