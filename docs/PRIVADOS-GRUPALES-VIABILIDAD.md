# Privados grupales — Estudio de viabilidad (2026-12-01)

> **ESTADO: CONSTRUIDO** — migración v1.38 + app v2026.12.01.7,
> con el diseño aprobado tal como se propuso aquí. El diseño
> final aplicado vive en docs/PRIVADOS-GRUPALES.md.

Pedido de Mario: un botón en el privado para invitar a más personas y
convertir la conversación 1:1 en una conversación grupal fuera de las
salas, sin crear otra sala. En los chats por salas clásicos el privado
siempre fue entre 2; un privado que crece a grupo pequeño sin salir de
la conversación es un diferenciador real en este género.

## Veredicto: VIABLE, esfuerzo medio, sin bloqueos de arquitectura

## Estado actual (verificado en el código)

- `conversations` es una pareja estricta: `user_a`/`user_b` con
  UNIQUE y CHECK (user_a < user_b). Sin tipo ni título.
- `direct_messages` cuelga de `conversation_id`: sirve igual para
  grupos sin tocar su estructura. Lo mismo `dm_reactions`.
- Centinel YA analiza los privados (trigger `trg_safety_dm` sobre
  `direct_messages`): un privado grupal quedaría vigilado igual que
  el 1:1 desde el primer día.
- La purga de 3 h limpia `direct_messages`: aplica igual a grupos.
- Gato y Cine juntos son de pareja por diseño (invitación/anfitrión/
  invitado): quedan solo para el 1:1.
- La privacidad de los privados descansa en RLS sobre la pareja
  (user_a/user_b): es la parte delicada del cambio.

## Diseño propuesto (migración v1.38 + app)

1. `conversations` gana `kind` ('dm'|'group'), `title` y
   `created_by`. Nueva tabla `conversation_members`
   (conversation_id, uid, invited_by, joined_at).
2. **Convertir en el lugar** (lo que pidió Mario): el botón
   «Invitar a esta conversación» convierte ese 1:1 en grupo,
   siembra los miembros con la pareja y conserva el historial.
   Si luego ambos quieren un 1:1 puro, se crea uno nuevo
   (la búsqueda de pareja solo casa con kind='dm').
3. **Invitación con aceptación** (no agregar a la fuerza): la
   persona invitada recibe la invitación y acepta o rechaza, el
   mismo patrón que ya usan el Gato y el Cine. Respeta el
   interruptor de privados cerrados (con la excepción de favoritos,
   como hoy). Protección contra abuso y coherente con la línea
   de seguridad de la casa.
4. **Tope de 12 miembros** por grupo: íntimo, acota carga y abuso.
5. En el grupo: mensajes, reacciones, notas de voz y **zumbido
   grupal** (sacude a todos los miembros) funcionan; Gato y Cine
   juntos se ocultan (siguen en el 1:1). Cabecera con título,
   n.º de miembros y lista de miembros (con acceso a su ficha,
   reportar y bloquear como hoy). Mensajes de sistema «X se unió» /
   «X salió». Opciones: invitar (cualquier miembro), salir del
   grupo, y el creador puede renombrar y retirar miembros.
6. La pestaña Privados muestra los grupos con su título, n.º de
   miembros y último mensaje con el nick de quien lo envió.

## Riesgos y cuidados

- **RLS de privados**: al pasar a membresía hay que re-probar todo
  lo que hoy depende de la pareja: lectura de mensajes, reacciones,
  zumbidos, presencia, borrado de cuenta en cascada y la purga.
  Prueba de regresión completa del 1:1 antes de publicar.
- **Abuso** (agregar gente sin permiso): resuelto con aceptación
  previa + respeto a privados cerrados + tope de miembros.
- **Carga**: despreciable a esta escala; los índices existentes
  (dm_conv_time) sirven.

## Esfuerzo estimado

Una sesión de construcción completa (migración + app + pruebas),
comparable a «dos dueños por sala» + «reacciones en privados»
juntas. Sin costos nuevos.

## Decisiones para Mario (con recomendación)

1. Invitación con aceptación — **recomendado sí** (vs. agregar al
   instante, estilo WhatsApp: más fricción, menos abuso).
2. Tope de 12 miembros — **recomendado**.
3. Convertir el 1:1 en el lugar conservando el historial —
   **recomendado** (vs. crear un grupo nuevo separado).
