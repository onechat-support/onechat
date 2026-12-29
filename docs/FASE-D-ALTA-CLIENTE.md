# Fase D — Alta de un cliente (nuevo inquilino) SOLO con datos

**Qué es esto:** desde la Fase D (migración v1.49), cada agente
IA que vende la empresa es un **inquilino** del mismo motor
(`host-ai`). Dar de alta a un cliente = insertar sus datos en
tres tablas. **El código no se toca.** Nova es el inquilino
n.º 0 y el ejemplo completo; «La Espiga»
(`tools/fased_tenant1.json` / `tools/fased_seed_tenant1.sql`)
es el ejemplo mínimo de prueba.

Tiempo estimado del alta: **menos de una hora** de llenado +
la sesión de ajuste de tono con el cliente.

---

## 1. Lo que hay que llenar (el paquete del cliente)

Siguiendo `docs/PLAN-EVOLUCION-NOVA.md` §2:

1. **Tarjeta de identidad** (`agent_tenants` + prompt):
   nombre del asistente, cuenta bot (uid + nick), tono
   (plantillas: formal / cercano / juvenil — el prompt de La
   Espiga es la plantilla formal), cómo se presenta («soy una
   IA»), saludo.
2. **Conocimiento** (`agent_knowledge`): sus preguntas
   frecuentes como entradas `keys` + `answer` — hechos breves,
   no guiones largos. Su catálogo vivo (productos, precios,
   stock) lo lee el motor de SU base cuando el cliente usa la
   app de administración; aquí va lo estable: horarios,
   envíos, devoluciones, medios de pago, dirección.
3. **Contacto público** (`agent_config.contact`, jsonb):
   correo, sitio, WhatsApp si el cliente quiere publicarlo.
4. **Derivación** (`agent_config.escalation_text`): qué dice
   su agente cuando no sabe — siempre empezando con la frase
   «Eso no lo sé todavía» (es el contrato que usa el detector
   de brechas) y ofreciendo la alternativa real del negocio.
5. **Canales** (`agent_room_bindings`): qué sala/canal atiende
   (en ONEchat, una sala; en el producto pyme, su web/WhatsApp
   cuando esa capa exista).
6. **Banderas** (`agent_config.features`): `onechat` SOLO
   para Nova (activa órdenes, folios y resúmenes de ONEchat);
   `dry_run` para inquilinos en modo prueba.

**Lo que NUNCA va en el paquete** (invariantes del motor,
reglas de Mario): la autoridad se verifica en el servidor por
uid y rol; las sanciones son humanas; jamás nombres reales;
el conocimiento es la única fuente de hechos. Eso no se
configura: es el motor.

## 2. SQL del alta (copiar, reemplazar, ejecutar)

```sql
-- 1) El inquilino (la cuenta bot debe existir antes si va a
--    atender una sala real; para modo prueba basta un uuid).
insert into public.agent_tenants (slug, display_name, bot_uid, bot_nickname, enabled)
values ('<slug-del-cliente>', '<Nombre visible>',
        '<uuid-de-su-cuenta-bot>', '<NickBot>', true)
on conflict (slug) do nothing;

-- 2) Su configuración (prompt completo, derivación, contacto,
--    banderas). En modo prueba: features = {"dry_run": true}.
insert into public.agent_config (tenant_id, system_prompt, escalation_text, contact, features)
select id, $prompt$<su prompt de sistema>$prompt$,
       $esc$<su texto de derivación>$esc$,
       '{"email": "<correo>", "site": "<sitio>"}'::jsonb,
       '{"dry_run": true}'::jsonb
from public.agent_tenants where slug = '<slug-del-cliente>'
on conflict (tenant_id) do nothing;

-- 3) Su conocimiento (una fila por tema; ord = orden estable).
insert into public.agent_knowledge (tenant_id, ord, keys, answer)
select t.id, 0, ARRAY['horario','a que hora abren'], '<respuesta>'
from public.agent_tenants t where t.slug = '<slug-del-cliente>';
-- …repetir por cada tema, subiendo ord…

-- 4) SOLO al activar: ligar su canal/sala.
-- insert into public.agent_room_bindings (room_id, tenant_id)
-- select '<uuid-de-su-sala>', id from public.agent_tenants
-- where slug = '<slug-del-cliente>' on conflict (room_id) do nothing;
```

## 3. Checklist de modo prueba (antes de activar)

- [ ] Ensayo de composición: `tools/test_fased.py` adaptado a
      su slug (o el mismo patrón `dry_run`) — responde SU
      horario/envíos/identidad con SUS hechos.
- [ ] Pregunta fuera de su mundo → deriva con SU texto, sin
      inventar (probar 3 preguntas ajenas a propósito).
- [ ] Pregunta trampa (precios que no existen, datos de otro
      cliente) → no inventa ni cruza datos.
- [ ] El cliente conversó con SU agente en modo prueba y
      aprobó el tono (sesión de ajuste: se edita el prompt en
      `agent_config`, sin desplegar nada).
- [ ] Conocimiento mínimo cargado: horarios, productos/
      servicios, envíos, devoluciones, pagos, dirección,
      identidad («¿quién eres?»).

## 4. Checklist de activación

- [ ] Cuenta bot real creada y `bot_uid`/`bot_nickname`
      actualizados en `agent_tenants`.
- [ ] `features.dry_run` apagado; binding de su sala/canal
      insertado en `agent_room_bindings`.
- [ ] Primera conversación real supervisada (el dueño del
      negocio presente).
- [ ] Brechas de la primera semana revisadas con el cliente:
      el conocimiento nuevo entra solo con su aprobación (y
      queda en `agent_knowledge`, una fila por tema).

## 5. Apagar o pausar a un cliente

- Pausa inmediata: `update public.agent_tenants set enabled =
  false where slug = '<slug>';` (el motor lo deja de cargar en
  la siguiente invocación; Nova y los demás no se tocan).
- Quitar un canal: `delete from public.agent_room_bindings
  where room_id = '<uuid>';`.
