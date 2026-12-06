-- ONEchat · Migración v1.45 — Cine juntos libre en el Early
-- (decisión de Mario, 2026-12-04; ejecutada junto al panel de
-- folios, 2026-12-06, por su instrucción de incluirla en el
-- próximo cambio de la app).
--
-- Durante el Early, Cine juntos deja de ser Premium: cualquier
-- cuenta REGISTRADA puede abrir una sesión (los invitados no).
-- El interruptor vive en el servidor (app_policy.cine_free_all)
-- para poder revertirlo SIN republicar la app: con el flag en
-- false, cine_invite vuelve a exigir Premium/Staff y el
-- cliente muestra el aviso de siempre.

alter table public.app_policy
  add column if not exists cine_free_all boolean not null
    default true;

-- cine_invite (v1.24) con la puerta ampliada: Premium, equipo,
-- o cuenta registrada mientras el flag del Early esté activo.
create or replace function public.cine_invite(
    p_conversation uuid, p_other uuid, p_video_id text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_existing uuid; v_nick text;
begin
  if p_other = auth.uid() then return null; end if;
  if p_video_id is null or p_video_id !~ '^[A-Za-z0-9_-]{6,}$' then
    return null;
  end if;
  if not exists (
    select 1 from public.conversations c
     where c.id = p_conversation
       and ((c.user_a = auth.uid() and c.user_b = p_other)
         or (c.user_b = auth.uid() and c.user_a = p_other))
  ) then return null; end if;
  if not exists (
    select 1 from public.profiles
     where uid = auth.uid()
       and (is_premium or global_role in ('owner','staff')
            or (not is_guest and exists (
                  select 1 from public.app_policy
                   where id = 1 and cine_free_all)))
  ) then return null; end if;
  select id into v_existing from public.cine_sessions
   where conversation_id = p_conversation
     and status in ('invited','active')
   order by created_at desc limit 1;
  if v_existing is not null then return v_existing; end if;
  insert into public.cine_sessions
    (conversation_id, host_uid, guest_uid, video_id, updated_by)
  values (p_conversation, auth.uid(), p_other, p_video_id, auth.uid())
  returning id into v_id;
  select nickname into v_nick from public.profiles where uid = auth.uid();
  insert into public.notifications (uid, kind, payload)
  values (p_other, 'cine_invite',
          jsonb_build_object('session_id', v_id,
                             'from_uid', auth.uid(),
                             'from_nickname', v_nick,
                             'video_id', p_video_id));
  return v_id;
end $$;
