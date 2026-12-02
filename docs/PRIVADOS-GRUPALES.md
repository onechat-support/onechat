# Privados grupales — Diseño final (v1.38, app v2026.12.01.7)

Pedido de Mario (2026-12-01): un botón en el privado para
invitar a más personas y convertir la conversación 1:1 en una
conversación grupal fuera de las salas, sin crear otra sala.
Diseño aprobado en docs/PRIVADOS-GRUPALES-VIABILIDAD.md.

## Modelo de datos (migración v1.38)

- `conversations.kind`: `'dm'` (la pareja de siempre) o
  `'group'`. `conversations.title`: nombre del grupo (nullable;
  sin título, la app compone «Grupo de <nicks>»).
  `conversations.created_by`: quién convirtió el 1:1 (el
  «creador»: renombra y retira miembros).
- La `UNIQUE (user_a, user_b)` original se reemplazó por un
  índice único **parcial** (`WHERE kind='dm'`): una sola
  conversación 1:1 por pareja, pero la pareja puede tener su
  grupo (y un 1:1 nuevo tras convertir, y otro grupo si
  convierte también ese).
- `conversation_members` (conversation_id, uid, invited_by,
  joined_at): membresía de los grupos. Al convertir se siembra
  con la pareja original.
- `group_invites` (id, conversation_id, invitee_uid,
  invited_by, status pending|accepted|declined, created_at,
  responded_at): invitaciones con aceptación. Índice único
  parcial: como máximo una invitación pendiente por
  (conversación, invitado).
- Mensajes de sistema del grupo: `direct_messages` con
  `kind='system'` (el CHECK se amplió) y el código en el
  cuerpo, como en las salas: `sys:created`, `sys:joined`,
  `sys:left`, `sys:removed:<uid>`; el emisor es el actor (en
  `removed`, el creador; el retirado va en el cuerpo). Solo el
  servidor los inserta: la política de INSERT de clientes
  prohíbe `kind='system'`.

## Seguridad (RLS)

- Ayudante `is_conv_participant(conv, uid)` (security definer):
  participante = pareja (user_a/user_b) **o** miembro del
  grupo. Todas las políticas de privados lo usan ahora:
  lectura de `conversations`, lectura/inserción/marcado de
  leídos de `direct_messages` y las cuatro políticas de
  `dm_reactions` (v1.36). Ninguna condición del 1:1 se quitó:
  la pareja sigue entrando por la misma vía de siempre, y las
  políticas de inserción conservan destierro y congelamientos
  de Centinel de la v1.18.
- `conversation_members` y `group_invites`: lectura para
  participantes (y el invitado, en sus invitaciones); altas y
  bajas **solo por RPC** (sin políticas de escritura y con los
  privilegios revocados a `authenticated`).
- Guardas ajustadas: `dm_privacy_guard` y `nudge_guard` no
  aplican la regla de la pareja en grupos (la privacidad la
  gobierna la membresía); en 1:1 quedan intactas.
- Centinel sigue analizando los privados grupales: el trigger
  `trg_safety_dm` cubre todo `direct_messages`.

## RPCs (security definer, validan en el servidor)

- `convert_to_group(conv)`: solo la pareja; marca kind/created_by,
  siembra miembros y deja el mensaje `sys:created`. Idempotente.
- `invite_to_group(conv, invitee)`: solo miembros de un grupo;
  rechaza ya-miembro, invitación duplicada, **tope de 12** y
  privados cerrados del invitado (`dm_allowed`: dm_open o el
  invitante es favorito del invitado → error `dm_closed`).
- `respond_group_invite(invite, accept)`: solo el invitado y
  solo si está pendiente. Al aceptar revalida el tope de 12,
  da el alta y deja `sys:joined`. Al rechazar, sin acceso.
- `leave_group(conv)`: cualquier miembro; deja `sys:left`. Si
  sale el creador, `created_by` pasa al miembro más antiguo;
  si no queda nadie, la conversación se borra.
- `remove_group_member(conv, target)`: solo el creador; deja
  `sys:removed:<uid>`.
- `rename_group(conv, title)`: solo el creador; 1–60 caracteres.
- `group_my_invites()`: mis invitaciones pendientes con título,
  nick de quien invita, nicks de miembros y conteo (el invitado
  aún no puede leer el grupo: por eso va por RPC).

Errores como excepciones con código (`group_full`,
`dm_closed`, `already_member`, `already_invited`,
`not_participant`, `not_member`, `not_creator`…); la app los
traduce a mensajes claros.

## Ajustes colaterales

- `clear_my_private_history()` (v1.26): los 1:1 se borran al
  cerrar sesión como siempre; de los grupos solo se **sale**
  (se borra la membresía; el grupo continúa sin esa persona).
- `stats_on_dm` (logros, v1.37): el zumbido grupal suma
  «enviados» al emisor, pero no acredita un «recibido» a la
  pareja original del grupo.
- `getOrCreateConversation` (app): la búsqueda de pareja casa
  solo con `kind='dm'`; tras convertir, un privado nuevo entre
  los dos crea otra conversación.

## App (v2026.12.01.7)

- Botón de invitar (persona+) en la cabecera de todo privado.
  En 1:1: confirmación → conversión → selector de persona
  (favoritos + buscador por nickname). En grupo: selector
  directo. Errores del servidor con mensaje claro (privados
  cerrados, grupo lleno, ya miembro, ya invitado).
- Pestaña Privados: tarjetas de **invitaciones pendientes**
  arriba (Aceptar/Rechazar); filas de grupo con icono, título,
  «N miembros», último mensaje prefijado con el nick del autor
  (o «Tú:») y no leídos.
- Vista de grupo: cabecera con título y «N miembros · M en
  línea» (presencia de la conversación), hoja de miembros
  (ficha al tocar, invitar, renombrar/retirar si eres creador,
  salir del grupo), mensajes de sistema centrados y discretos,
  cada mensaje con el nick de su autor, reacciones como en el
  1:1, notas de voz y **zumbido grupal**. Gato y Cine juntos se
  ocultan (solo 1:1). Si te retiran con la página abierta, se
  cierra con aviso.
- Al llegar un mensaje de sistema en vivo, la lista de
  miembros se refresca sola.

## Límites y reglas

- Máximo **12 miembros** por grupo (servidor, al invitar y al
  aceptar).
- Nadie entra sin aceptar; la invitación respeta los privados
  cerrados con excepción de favoritos.
- La purga de 3 h limpia los mensajes de grupo como los demás
  privados; la conversación y su membresía permanecen.

## Pruebas

`tools/test_privados_grupales.py` (API, cuentas ZethGrp*):
ciclo completo convertir→invitar→aceptar→escribir/leer con un
no-miembro sin acceso; rechazo sin acceso; salida efectiva;
regresión 1:1 (conversación nueva separada y privada,
reacciones y zumbido en 1:1 y en grupo); tope de 12 al invitar
y al aceptar. La prueba 6 (trigger de Centinel activo) es una
consulta SQL de una línea incluida en el propio script.
