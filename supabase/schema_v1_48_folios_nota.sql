-- ============================================================
-- ONEchat · Migración v1.48 — Nota de resolución en los folios
-- Pedido de Mario (2026-12-06): al resolver o rechazar un folio,
-- el Staff puede dejar el MOTIVO; Nova lo cuenta al usuario
-- cuando pregunta por el estado de su solicitud.
--  · agent_requests.resolution_note (texto, nullable)
--  · staff_set_request_status acepta p_note (opcional); al
--    reabrir (pending) la nota se limpia.
--  · staff_list_requests incluye resolution_note en la salida.
-- Reversible: drop column + restaurar las funciones de v1.47.
-- ============================================================

alter table public.agent_requests
  add column if not exists resolution_note text;

-- La firma cambia (3 args): se elimina la de 2 para no dejar
-- una sobrecarga ambigua en PostgREST.
drop function if exists public.staff_set_request_status(bigint, text);

create or replace function public.staff_set_request_status(
    p_id bigint, p_status text, p_note text default null)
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
         resolution_note = case when p_status = 'pending'
                            then null
                            else nullif(left(trim(
                              coalesce(p_note, '')), 1000), '')
                           end,
         updated_at = now()
   where id = p_id
   returning * into v_row;
  if v_row.id is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  return row_to_json(v_row)::jsonb;
end $$;
grant execute on function
  public.staff_set_request_status(bigint, text, text)
  to authenticated;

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
                   resolved_by, resolution_note,
                   created_at, updated_at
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
