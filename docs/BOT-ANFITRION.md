# ONEchat — UNO, el bot anfitrión (Fase 1)

Documento operativo (2026-11-30). UNO es el bot anfitrión
**visible** del chat: el complemento simpático de Centinel.
Centinel sigue silencioso cuidando la seguridad; UNO está para
que ninguna sala se sienta muerta: saluda, ayuda y conversa.

**Reglas de oro** (decisiones de diseño, no negociables sin
pedirlo a Mario):

- UNO **se identifica siempre como bot**: su bio lo declara, la
  app muestra una pastilla «BOT» junto a su nick y jamás finge
  ser un usuario ni una persona.
- UNO **nunca sanciona ni modera**: no silencia, no expulsa, no
  destierra. Los castigos son de humanos (código de conducta).
- **Volumen bajo**: máximo 1 mensaje del bot por sala cada
  5 minutos, pase lo que pase.
- Sus mensajes **pasan por Centinel** como los de cualquiera:
  el trigger de análisis no lo exime.

## Qué hace en la Fase 1 (solo General y Ayuda)

1. **Bienvenida** — Cuando un perfil con menos de 24 h escribe
   su **primer mensaje** en General o Ayuda, UNO lo saluda por
   su nick, cuenta en una línea de qué va la sala y le deja una
   pregunta fácil (¿de qué país vienes? ¿cuál es tu sala?).
   Una sola bienvenida por usuario, para siempre (registro en
   `bot_greetings`).
2. **Comandos con «!»** en esas salas:
   - `!ayuda` — qué puede hacer UNO y la lista de comandos.
   - `!reglas` — resumen del código de conducta.
   - `!salas` — cómo están organizadas las 30 salas.
   - `!cine` — el catálogo libre de Cine juntos y cómo abrir
     una sesión.
   - `!app` — enlace a getonechat.com/descargar.html.
   Cooldown: 1 comando atendido por usuario cada 1 minuto.
3. **Rompehielos anti-silencio** (solo la General): si hubo
   actividad humana en los últimos 30 min pero silencio en los
   últimos 10 min, UNO lanza UN tema del banco rotativo.
   Máximo 1 por hora, solo entre 08:00 y 23:00 (hora del
   Pacífico), y nunca dos mensajes del bot seguidos sin un
   humano entre ambos.

## Arquitectura

- **Cuenta propia**: UNO, uid
  `f8b3165e-193a-41ad-b6eb-bc358691b780`, rol global `user`.
  Vive en `~/workspace/projects/onechat/.bot/` (sesión con
  token de refresco, chmod 600, fuera de git), con el mismo
  patrón que la cuenta del equipo alfa (PruebaZeth).
  ⚠️ El alta por **correo** quedó pendiente: el envío de
  correos de Auth (SMTP/Brevo) está fallando para TODOS los
  registros nuevos (verificado 2026-11-30 con tres direcciones:
  «Error sending confirmation email»). Cuando se repare el
  SMTP, conviene darle a UNO un correo y contraseña. El motor
  no depende de esto: publica con el rol de servicio.
- **Motor**: Edge Function `host-bot`
  (`supabase/functions/host-bot/index.ts`), invocada por
  **pg_cron cada 1 minuto** vía pg_net (migración v1.31).
  Desplegarla con **Verify JWT activado** (la llamada de cron
  lleva la clave publishable, pública por diseño).
  En cada pasada: lee los mensajes nuevos desde su cursor
  (`bot_state.cursor.last_id`, ids de `room_messages`), decide
  y publica insertando en `room_messages` como UNO vía service
  role. Es **idempotente**: el cursor avanza al final de la
  pasada y cada respuesta a comando queda registrada en
  `bot_actions` con el id del mensaje que la disparó (único).
- **Estado** (migración `supabase/schema_v1_31_host_bot.sql`):
  - `bot_state` (clave/valor): `config` (enabled, salas, uids),
    `cursor`, `icebreaker` (último rompehielos e índice).
  - `bot_greetings`: bienvenidas ya dadas.
  - `bot_actions`: bitácora de acciones (comando/bienvenida/
    rompehielos).
  Las tres con RLS activa y **sin políticas**: solo el rol de
  servicio las toca.
- **Insignia en la app**: `AppConfig.botUid` (lib/config.dart)
  y la pastilla «BOT» en `rankIcons()` (lib/user_sheet.dart),
  que se usa en los mensajes de sala y en la ficha. Llegó con
  la **v2026.11.30.2** (web). La APK la recibirá en la próxima
  compilación Android; la política de versiones no se tocó.

## Cómo apagarlo

- **Apagado total e inmediato** (editor SQL de Supabase):

  ```sql
  update public.bot_state
  set value = value || '{"enabled": false}'::jsonb,
      updated_at = now()
  where key = 'config';
  ```

  Para reactivar, el mismo update con `true`. Con
  `enabled = false` la función responde y no publica nada.
- **Apagado definitivo**: además, `select
  cron.unschedule('host-bot-1min');`

## Cómo editar sus textos

- **Rompehielos**: la lista `ICEBREAKERS` al inicio de
  `supabase/functions/host-bot/index.ts`. Añadir/quitar frases
  y redesplegar la función. Tono: español de chat, preguntas
  abiertas, sin marcas comerciales ni temas sensibles.
- **Respuestas a comandos y bienvenidas**: las funciones
  `commandReply()` y `welcomeText()` en el mismo archivo.
- **Salas atendidas**: el arreglo `rooms` (y `general_room_id`)
  en `bot_state.config` — se cambia por SQL, sin redesplegar.

## Pruebas

Driver espejo de la lógica contra la base real:
`tools/host_bot_driver.py` (el estado vive en un JSON local;
la función real usa las tablas de la v1.31). Sirve para
repetir las pruebas tras el despliegue y comparar.

Resultados del 2026-11-30 (cuentas ZethUno*):

- ✅ `!ayuda` (Ayuda) y `!reglas` (General): respuestas
  correctas publicadas como UNO.
- ✅ Límites: un segundo comando del mismo usuario dentro del
  minuto no recibe respuesta (cooldown + tope por sala).
- ✅ Rompehielos: con actividad humana hace 15 min y silencio
  (sala Canadá, retrofechando el mensaje), salió exactamente
  UNO; la segunda evaluación quedó bloqueada por la regla de
  1 por hora.
- ✅ Bienvenida: el primer mensaje de un perfil nuevo
  (ZethUnoA) en la General recibió la bienvenida de UNO; su
  segundo mensaje no la repitió.
- ✅ `enabled = false`: con un `!ayuda` pendiente en la
  General, la pasada no publicó nada (silencio total).

Los mensajes de prueba en salas se purgan solos a las 3 h
(pg_cron de la v1.25). Los perfiles ZethUno* quedan como
cuentas de prueba del proyecto.

## Qué falta para la Fase 2 (cuando Mario lo pida)

- **Trivia de sala** con puntos y ranking semanal (el juego
  clásico de los bots de chat latinos).
- Rituales: saludo de la mañana en la General, anuncio de
  noche de Cine juntos, bienvenida de regreso a testers
  conocidos.
- Configuración por sala (que cada dueño/moderador decida si
  UNO atiende su sala), extendiendo `bot_state.config`.
- Avisos amables anti-flood/mayúsculas (sin sancionar jamás).
- Darle correo propio a la cuenta cuando el SMTP de Auth
  vuelva a funcionar.
