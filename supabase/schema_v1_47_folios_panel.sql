-- ONEchat · Migración v1.47 — Panel de folios de Nova
-- (pedido de Mario, 2026-12-06: los folios que genera Nova
-- deben ser visibles y RESOLUBLES dentro de la app, con
-- acceso SOLO del dueño y el Staff global — los dueños de
-- sala y moderadores NO entran aquí).
--
-- Mismo patrón que los paneles v1.29: la tabla agent_requests
-- sigue sin políticas para clientes; todo pasa por RPC
-- security definer que verifican is_global_staff() (v1.29).
-- Al resolver, el RPC firma con el nick de quien resolvió
-- (resolved_by) y Nova lee ese mismo estado cuando el usuario
-- involucrado le pregunta por su solicitud: el circuito se
-- cierra solo.

-- ---------- Lista de folios (Staff) ----------
create or replace function public.staff_list_requests(
    p_status text default null)
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare v_uid uuid := auth.uid(); v_out jsonb;
begin
  if v_uid is null or not public.is_global_staff(v_uid) then
    return jsonb_build_object('error', 'forbidden');
  end if;
  select jsonb_build_object(
    'pending_count',
      (select count(*) from public.agent_requests
        where status = 'pending'),
    'requests',
      coalesce((
        select jsonb_agg(row_to_json(r))
          from (
            select id, kind, uid, nickname, detail, status,
                   resolved_by, created_at, updated_at
              from public.agent_requests
             where p_status is null or status = p_status
             order by (status = 'pending') desc, id desc
             limit 200
          ) r
      ), '[]'::jsonb)
  ) into v_out;
  return v_out;
end $$;
grant execute on function public.staff_list_requests(text)
  to authenticated;

-- ---------- Resolver un folio (Staff) ----------
create or replace function public.staff_set_request_status(
    p_id bigint, p_status text)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_nick text;
  v_row public.agent_requests;
begin
  if v_uid is null or not public.is_global_staff(v_uid) then
    return jsonb_build_object('error', 'forbidden');
  end if;
  if p_status not in ('pending', 'done', 'rejected') then
    return jsonb_build_object('error', 'bad_status');
  end if;
  select nickname into v_nick from public.profiles
   where uid = v_uid;
  update public.agent_requests
     set status = p_status,
         resolved_by = case when p_status = 'pending'
                            then null else v_nick end,
         updated_at = now()
   where id = p_id
   returning * into v_row;
  if v_row.id is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  return row_to_json(v_row)::jsonb;
end $$;
grant execute on function public.staff_set_request_status(bigint, text)
  to authenticated;

-- ---------- Brechas de conocimiento (Staff, solo lectura) ----
create or replace function public.staff_list_gaps()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare v_uid uuid := auth.uid(); v_out jsonb;
begin
  if v_uid is null or not public.is_global_staff(v_uid) then
    return jsonb_build_object('error', 'forbidden');
  end if;
  select jsonb_build_object(
    'gaps',
      coalesce((
        select jsonb_agg(row_to_json(g))
          from (
            select id, nickname, question, topic, created_at
              from public.agent_knowledge_gaps
             order by id desc
             limit 100
          ) g
      ), '[]'::jsonb)
  ) into v_out;
  return v_out;
end $$;
grant execute on function public.staff_list_gaps()
  to authenticated;
