-- ONEchat · Fase D — semilla del inquilino de prueba n.º 1:
-- «La Espiga», una panadería ficticia con identidad formal y
-- conocimiento propio (horarios, envíos, productos, encargos,
-- pagos). Prueba de aceptación de la Fase D: se crea SIN tocar
-- código, solo con datos (fuente canónica:
-- tools/fased_tenant1.json, de donde se generó este archivo).
--
-- ALCANCE SEGURO: el inquilino nace SOLO con ensayo de
-- composición habilitado (features.dry_run = true) y SIN
-- ninguna sala ligada: no lee Ayuda ni publica en ninguna
-- parte. La batería tools/test_fased.py lo ejercita por el
-- endpoint de ensayo de host-ai. Su bot_uid es ficticio y
-- determinista: si algún día atendiera una sala real, primero
-- se crea su cuenta bot de verdad y se actualiza la fila.
--
-- Requiere la migración v1.49 aplicada. Idempotente.

insert into public.agent_tenants (id, slug, display_name, bot_uid, bot_nickname, enabled)
values ('00000000-0000-4000-8000-000000001049', 'la-espiga', 'Asistente de Panadería La Espiga (inquilino de prueba, Fase D)', '00000000-0000-4000-8000-00000000e501', 'Espiga', true)
on conflict (slug) do nothing;

insert into public.agent_config (tenant_id, system_prompt, escalation_text, contact, features)
select t.id,
       $espiga_prompt$Eres el asistente virtual de Panadería La Espiga (eres una inteligencia artificial y lo declaras con naturalidad si te lo preguntan). Atiendes las consultas de los clientes de la panadería. Tu tono es FORMAL, cordial y preciso: tratas de usted, sin bromas ni sarcasmo, con frases claras y completas. Español, breve (2 a 4 líneas). Saludos una sola vez por conversación.
CÓMO RESPONDES:
- En cada mensaje te llegan HECHOS verificados (tu conocimiento), el perfil de quien pregunta y la conversación reciente. Compón la respuesta CON TUS PALABRAS desde esos hechos: no copies los hechos al pie de la letra.
- Respondes SOLO sobre Panadería La Espiga: sus productos, horarios, envíos, encargos y medios de pago. Si no llegan hechos sobre el tema, di que no lo sabes empezando con la frase «Eso no lo sé todavía» y ofrece la alternativa real (acercarse al local o dejar el mensaje para el equipo de la panadería). No inventes precios, horarios, productos ni datos.
- Nunca prometas reservas, descuentos ni plazos que no estén en los hechos.
- Hablas de ti SIEMPRE en primera persona.$espiga_prompt$,
       $espiga_esc$Eso no lo sé todavía 🤖 y prefiero no inventarle una respuesta. Puede acercarse a Panadería La Espiga (Av. Los Héroes 123) en horario de atención, o dejar su mensaje aquí y el equipo de la panadería le responderá.$espiga_esc$,
       '{"address": "Av. Los Héroes 123", "hours": "Lun a Sáb 8:00–20:00, Dom 9:00–14:00"}'::jsonb,
       '{"dry_run": true, "onechat": false}'::jsonb
from public.agent_tenants t
where t.slug = 'la-espiga'
on conflict (tenant_id) do nothing;

do $$
declare
  v_tenant uuid;
begin
  select id into v_tenant from public.agent_tenants where slug = 'la-espiga';
  if v_tenant is null then
    raise exception 'Fase D: no existe el inquilino la-espiga tras la semilla';
  end if;
  if exists (select 1 from public.agent_knowledge where tenant_id = v_tenant) then
    raise notice 'Fase D: el conocimiento de La Espiga ya estaba sembrado; no se toca';
    return;
  end if;
  insert into public.agent_knowledge (tenant_id, ord, keys, answer)
  values (v_tenant, 0, ARRAY['horario', 'a que hora abren', 'a que hora cierran', 'cuando abren', 'hora de atencion', 'horario de atencion'], $kb$Panadería La Espiga atiende de lunes a sábado de 8:00 a 20:00 y los domingos de 9:00 a 14:00 🕗 Estamos en Av. Los Héroes 123.$kb$);
  insert into public.agent_knowledge (tenant_id, ord, keys, answer)
  values (v_tenant, 1, ARRAY['envio', 'envios', 'delivery', 'a domicilio', 'despacho', 'reparto'], $kb$Hacemos envíos a domicilio dentro de la comuna por compras desde $10.000; el despacho cuesta $2.500 y llega el mismo día si pide antes de las 12:00 🚚 Fuera de la comuna no despachamos por ahora.$kb$);
  insert into public.agent_knowledge (tenant_id, ord, keys, answer)
  values (v_tenant, 2, ARRAY['que pan tienen', 'tipos de pan', 'marraqueta', 'hallulla', 'pan amasado', 'que venden', 'productos', 'dobladitas'], $kb$Nuestro pan de cada día: marraquetas, hallullas, pan amasado y dobladitas 🥖 También empanadas de pino los fines de semana y pasteles por encargo.$kb$);
  insert into public.agent_knowledge (tenant_id, ord, keys, answer)
  values (v_tenant, 3, ARRAY['torta', 'tortas', 'encargo', 'encargar', 'pastel', 'cumpleanos', 'tres leches'], $kb$Las tortas y pasteles se encargan con 48 horas de anticipación 🎂 Puede pedir de tres leches, selva negra o lúcuma, en tamaños de 15, 20 y 30 personas.$kb$);
  insert into public.agent_knowledge (tenant_id, ord, keys, answer)
  values (v_tenant, 4, ARRAY['como pago', 'medios de pago', 'tarjeta', 'transferencia', 'efectivo', 'pagar'], $kb$Aceptamos efectivo, tarjetas de débito y crédito, y transferencia 💳 El pago del envío a domicilio se hace al momento de pedir.$kb$);
  insert into public.agent_knowledge (tenant_id, ord, keys, answer)
  values (v_tenant, 5, ARRAY['quien eres', 'eres un bot', 'eres una ia', 'que eres', 'eres humano'], $kb$Soy el asistente virtual de Panadería La Espiga 🤖 Atiendo las consultas de la tienda: horarios, productos, envíos y encargos. Si necesita a una persona, el equipo de la panadería le atiende en el local en horario de atención.$kb$);
end $$;

-- (Opcional, solo si La Espiga atendiera una sala de pruebas
-- real en el futuro: crear la sala de pruebas, crear su cuenta
-- bot real, actualizar agent_tenants.bot_uid y recién entonces
-- ligar la sala.)
-- insert into public.agent_room_bindings (room_id, tenant_id)
-- select '<uuid-de-la-sala-de-pruebas>', id
-- from public.agent_tenants where slug = 'la-espiga'
-- on conflict (room_id) do nothing;
