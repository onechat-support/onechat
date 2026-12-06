-- ONEchat · Migración v1.39 — Nova, la anfitriona IA (sala Ayuda)
-- (pedido de Mario, 2026-12-04; autorización expresa de
-- ejecución del mismo día)
--
-- Nova es la asistente con INTELIGENCIA ARTIFICIAL de ONEchat:
-- atiende la sala Ayuda respondiendo dudas sobre la app desde
-- una base de conocimiento cerrada (docs del proyecto). Se
-- identifica siempre como IA, nunca sanciona ni modera, y su
-- volumen está limitado por diseño (30 s por usuario, 1
-- respuesta por minuto en la sala, 20 por hora). Centinel
-- (v1.18) no cambia: también analiza los mensajes de Nova.
--
-- Piezas (todas reutilizan la infraestructura de la v1.31):
--  1) bot_state 'ai_config': configuración propia de Nova
--     (enabled, uid, sala Ayuda). Apagado independiente de UNO.
--  2) bot_state 'ai_cursor': su cursor de lectura (arranca en
--     el último mensaje: no reacciona a mensajes anteriores).
--  3) bot_actions con kind='ai_answer': bitácora e
--     idempotencia (ref_message_id único), como los comandos
--     de UNO.
--  4) UNO aprende a ignorarla: su uid se suma a skip_uids de
--     'config' (si no, UNO le daría la bienvenida como a
--     cualquier perfil nuevo).
--  5) pg_cron cada 1 minuto invocando la Edge Function
--     host-ai por HTTP (pg_net), con la clave publishable
--     (pública por diseño; la función se despliega con
--     «Verify JWT» activado y respeta enabled=false).
--
-- Motor LLM: la función llama a Groq (nivel gratuito) SOLO si
-- existe el secreto GROQ_API_KEY (panel: Edge Functions →
-- Secrets). Sin ese secreto responde el motor local por
-- palabras clave sobre la misma base de conocimiento: Nova
-- funciona igual, sin costo. La cuenta bot de Nova se creó por
-- la ruta backend de UNO (registro anónimo + perfil):
-- uid 843eb0a7-2918-4b2b-b74a-0d3d742d87af, sesión en .bot/.

insert into public.bot_state (key, value) values
  ('ai_config', jsonb_build_object(
     'enabled', true,
     'bot_uid', '843eb0a7-2918-4b2b-b74a-0d3d742d87af',
     'bot_nickname', 'Nova',
     'room_id', 'a755b610-5c1f-4d35-92a5-0f9625962159',
     'skip_uids', jsonb_build_array()
   ))
on conflict (key) do nothing;

insert into public.bot_state (key, value)
values ('ai_cursor', jsonb_build_object(
  'last_id', (select coalesce(max(id), 0) from public.room_messages)))
on conflict (key) do nothing;

-- UNO ignora a Nova (no bienvenida ni respuestas entre bots).
update public.bot_state
set value = jsonb_set(
      value, '{skip_uids}',
      case when value->'skip_uids'
                @> '["843eb0a7-2918-4b2b-b74a-0d3d742d87af"]'::jsonb
           then value->'skip_uids'
           else (value->'skip_uids')
                || '["843eb0a7-2918-4b2b-b74a-0d3d742d87af"]'::jsonb
      end),
    updated_at = now()
where key = 'config';

-- ---------- Invocación cada 1 minuto ----------
create extension if not exists pg_net;

do $$
begin
  perform cron.unschedule('host-ai-1min');
exception when others then
  null;  -- aún no existía
end $$;

select cron.schedule(
  'host-ai-1min',
  '* * * * *',
  $$
  select net.http_post(
    url := 'https://jsdyoqmgdkqlkucebjmt.supabase.co/functions/v1/host-ai',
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
--   where key = 'ai_config';
-- Apagado definitivo: además,
--   select cron.unschedule('host-ai-1min');
