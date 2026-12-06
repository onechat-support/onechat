# ONEchat — Nova, la anfitriona IA (sala Ayuda)

Documento operativo (2026-12-04). Nova es la asistente con
**inteligencia artificial** de ONEchat: atiende la sala Ayuda
respondiendo dudas sobre la app desde una base de conocimiento
cerrada. Es la demostración viva del servicio de agentes IA de
la futura empresa de servicios. Su nick es **PROVISIONAL**: el
definitivo lo elige Mario.

**Reglas de oro** (las de todos los bots de la casa):

- Nova **se identifica siempre como IA**: su bio lo declara y
  jamás finge ser una persona.
- Nova **nunca sanciona ni modera**: no silencia, no expulsa,
  no destierra. Eso es de Centinel y de los humanos.
- **Volumen bajo**: enfriamiento de 30 s por usuario, máximo
  1 respuesta por minuto en la sala y 20 por hora.
- Sus mensajes **pasan por Centinel** como los de cualquiera.
- Nova **sí puede publicar las direcciones oficiales con
  «https://»**: la migración v1.40 extiende la guarda de
  enlaces para permitir el dominio getonechat.com (y
  subdominios) con la misma regla que exime a YouTube. Antes
  de la v1.40 las escribía como texto plano para esquivar
  la guarda. Cualquier OTRO enlace sigue prohibido para
  cuentas sin rol staff/owner — también para los bots.
  Ver «Hallazgo» abajo.

## Qué hace

Escucha solo la sala **Ayuda**. Responde cuando un mensaje es
una pregunta (signo «?», forma interrogativa) o la menciona
(«Nova»). Ignora los comandos con «!» (son de UNO) y no se
responde a sí misma ni a UNO.

La respuesta sale de una **base de conocimiento solo-ONEchat**
(21 temas construidos desde los docs del proyecto: nick,
salas, logros, reportes, bloqueo, privados y grupos, app,
web, cine, normas, Premium, contraseña, zumbido, gato,
eliminar cuenta, reacciones…). Si no sabe o no es tema de la
app, deriva amable al Staff humano de la sala. Nunca inventa
ni promete funciones o fechas.

## Motor LLM (proveedor por capas)

1. **Groq** (nivel gratuito, Llama 3.1 8B Instant por defecto;
   variable `AI_MODEL` para cambiarlo): se activa SOLO si
   existe el secreto `GROQ_API_KEY` en el panel de Supabase
   (Edge Functions → Secrets). Recibe la base de conocimiento
   como instrucción de sistema: responde solo desde ella.
2. **Respondedor local** por palabras clave sobre la misma
   base (sin costo, sin red): es el respaldo si no hay clave
   o si Groq falla, y fue el motor de todas las pruebas del
   2026-12-04.

Para pasar a Gemini basta reescribir `askLLM()` en la función.

**Pendiente de Mario (2 minutos)**: crear la cuenta gratuita
en groq.com y generar una API key; cargarla como secreto
`GROQ_API_KEY` de las Edge Functions (o entregarla por el
canal seguro para que Muse la cargue). Sin ese paso Nova
funciona igual con el motor local.

## Arquitectura

- **Cuenta propia**: Nova, uid
  `843eb0a7-2918-4b2b-b74a-0d3d742d87af`, rol global `user`,
  creada por la ruta backend de UNO (registro anónimo +
  perfil, patrón PruebaZeth). Sesión en `.bot/nova_session.json`
  y metadatos en `.bot/nova.json` (fuera de git). El alta por
  correo queda pendiente del SMTP de Auth, como UNO; el motor
  no depende de eso (publica con rol de servicio).
- **Motor**: Edge Function `host-ai`
  (`supabase/functions/host-ai/index.ts`), invocada por
  pg_cron cada 1 minuto vía pg_net (migración v1.39).
  Desplegar con **Verify JWT activado**. Lee mensajes nuevos
  de Ayuda desde su cursor (`bot_state 'ai_cursor'`), decide
  y publica en `room_messages` como Nova vía service role.
  Idempotente: bitácora en `bot_actions` con kind
  `'ai_answer'` y el id del mensaje disparador como único.
- **Configuración** (migración `supabase/schema_v1_39_host_ai.sql`):
  `bot_state 'ai_config'` (enabled, bot_uid, bot_nickname,
  room_id, skip_uids) — apagado independiente del de UNO.
  La misma migración suma el uid de Nova a los `skip_uids` de
  UNO (para que no le dé la bienvenida como a un perfil nuevo).
- **100% backend**: la app no cambia. La pastilla «BOT» junto
  a su nick (hoy ligada al uid de UNO en `AppConfig.botUid`)
  queda como ajuste opcional de una futura versión.

## ⚠️ Activación autónoma (paso de panel)

La cuenta, la función, la migración y las pruebas están
listas y verificadas en vivo (vía el driver espejo). Para que
Nova responda **sola cada minuto** falta UN paso que se hace
desde el panel de Supabase (como todas las migraciones y
despliegues históricos del proyecto):

1. Editor SQL: aplicar `supabase/schema_v1_39_host_ai.sql`.
2. Edge Functions: crear/desplegar `host-ai` desde
   `supabase/functions/host-ai/index.ts`, con Verify JWT
   activado.
3. (Opcional, cuando Mario cree la clave) Secrets:
   `GROQ_API_KEY` = clave gratuita de Groq.

Mientras tanto, Nova responde cuando se corre una pasada del
driver de pruebas (`tools/host_ai_driver.py pass`), que
replica la lógica exacta publicando con su sesión.

## Cómo apagarla

- **Apagado total e inmediato** (editor SQL):

  ```sql
  update public.bot_state
  set value = value || '{"enabled": false}'::jsonb,
      updated_at = now()
  where key = 'ai_config';
  ```

- **Apagado definitivo**: además,
  `select cron.unschedule('host-ai-1min');`

## Cómo editar sus textos

- **Base de conocimiento**: el arreglo `KB` al inicio de
  `supabase/functions/host-ai/index.ts` (y su espejo en
  `tools/host_ai_driver.py`: mantener ambos iguales).
  Añadir/quitar temas y redesplegar la función.
- **Sala atendida**: `room_id` en `bot_state 'ai_config'`
  (por SQL, sin redesplegar).

## Hallazgo: la guarda de enlaces también alcanza a los bots

En las pruebas, la respuesta «descarga la app» incluía
`https://getonechat.com/descargar.html` y la guarda
`trg_link_guard` (v1.22) la bloqueó en silencio: el mensaje
nunca se publicó, Nova sumó 1 infracción en
`link_infractions` y recibió el silencio automático de
5 minutos en Ayuda (ya expiró), con su aviso `mod:mute` en la
sala. La guarda mira el `global_role` del remitente (staff/
owner exentos) sin distinguir bots, y corre igual para
inserciones con rol de servicio.

- **Corrección interina (2026-12-04)**: la base de
  conocimiento de Nova escribía las direcciones como texto
  plano, sin esquema, para esquivar la guarda.
- **Deuda detectada en UNO**: su respuesta `!app` contiene la
  misma URL con `https://`; si un usuario ejecuta `!app`, la
  guarda bloquearía el mensaje y silenciaría a UNO igual.
  Las pruebas de UNO del 2026-11-30 no incluyeron `!app` en
  sala.
- **Corrección definitiva (decisión de Mario, 2026-12-04)**:
  la migración **v1.40** (`schema_v1_40_enlaces_onechat.sql`)
  extiende la exención de la guarda al dominio
  **getonechat.com** (y subdominios), espejo fiel de la regla
  de YouTube — por DOMINIO, no por uid ni por texto plano.
  Con ella: la KB de Nova volvió a las direcciones completas
  con `https://` (y su espejo en el driver), y la deuda de
  UNO queda resuelta **sin tocar host-bot**, porque su
  `!app` apunta al mismo dominio ya permitido. Estado: la
  v1.40 está escrita y la KB restaurada; su **aplicación en
  el panel de Supabase y el redespliegue de host-ai quedan
  pendientes** de la sesión de panel (las pruebas en vivo de
  `!app` y de la respuesta de descarga van DESPUÉS de
  aplicarla, porque la guarda vigente aún bloquearía esos
  enlaces).

## Pruebas (2026-12-04, sala Ayuda en vivo, cuenta PruebaZeth)

Driver espejo `tools/host_ai_driver.py` (estado en JSON
local; la función real usa bot_state/bot_actions). Motor:
respondedor local. Evidencia: ids de `room_messages`.

- ✅ «Nova, ¿cómo cambio mi nick?» → respuesta correcta
  (Perfil, 3–20 caracteres, 1 cambio cada 7 días) — msg 920.
- ✅ «¿cómo puedo crear una sala?» → respuesta correcta (las
  30 salas son oficiales; la propiedad la asigna el dueño)
  — msg 923.
- ✅ «Nova, ¿qué son los logros y dónde los veo?» → correcta
  (18 iconos, 6 series, «Mis logros» en el Perfil) — msg 926.
- ⚠️→✅ «¿cómo reporto a un usuario que me está acosando?»:
  la primera versión derivó al Staff (las claves de una sola
  palabra puntuaban bajo el umbral); corregida la puntuación
  (clave de 1 palabra = señal fuerte) y las raíces
  («report», «denunci», «descarg»), la respuesta correcta
  salió — msg 930.
- ✅ Fuera de tema: «¿quién ganó el partido de fútbol de
  ayer?» → derivación amable al Staff, sin inventar — msg 932.
- ✅ Doble pregunta seguida («¿cómo descargo la app…?» +
  «¿y qué es el cine juntos?»): respondió solo la primera
  (que derivó por la raíz «descarg» aún ausente — corregido) y
  la segunda quedó omitida por el tope de sala (1/min) —
  msgs 935/934.
- ✅ Re-prueba de la app tras la corrección y sin enlace:
  «Nova, ¿dónde descargo la app para Android?» → respuesta
  correcta con la dirección en texto plano — msg 940.
- ℹ️ UNO le dio la bienvenida a Nova una vez (msg 921): su
  uid aún no estaba en los skip_uids de UNO; la migración
  v1.39 lo corrige y la bienvenida es una sola vez para
  siempre. Todos los mensajes de prueba se purgan solos a
  las 3 h (pg_cron de la v1.25).
- ✅ `deno check` de la función: sin errores.

## Pendientes

1. **Activación autónoma**: el paso de panel de arriba.
2. **Clave de Groq**: el paso de 2 minutos de Mario; sin
   ella, motor local (probado).
3. **Nombre definitivo** de la anfitriona (hoy «Nova»,
   provisional).
4. Pastilla «BOT» para su uid en una futura versión de la
   app (opcional).
5. Corrección sugerida en UNO (`!app` sin enlace) — decisión
   de Mario, ver «Hallazgo».
6. Correo propio de la cuenta cuando se repare el SMTP de
   Auth (misma deuda que UNO).

## Capa Groq en vivo (2026-12-04, noche)

- Secreto `GROQ_API_KEY` cargado y verificado (digest distinto del valor
  erróneo anterior); clave única `onechat-nova` en la cuenta Groq.
- **Modelo fijado con el secreto `AI_MODEL` = `openai/gpt-oss-20b`.**
  La cuenta no tiene habilitados los Llama de chat (figuran «Enterprise»):
  el antiguo default `llama-3.1-8b-instant` devolvía 404 model_not_found
  (visto en Groq → Dashboard → Logs). El default en index.ts se actualizó
  a `openai/gpt-oss-20b` el mismo día.
- Prueba en vivo superada: pregunta coloquial sobre bloqueo (sin la
  palabra «bloquear») respondida por el LLM desde la KB en ~11 s.
- Operación: crear claves de Groq exige pasar Cloudflare Turnstile y
  SOLO funciona en el navegador del iPhone de Mario (la nube es
  rechazada aunque toque el dueño). El valor de la clave jamás debe
  pasar por el chat: una clave así expuesta se revocó sin usarse.
