# Sistema anti-spam de salas — rediseño (directiva de Mario, 2026-12-05)

**Directiva:** la sala Ayuda queda FUERA del sistema anti-spam (es
terreno del Staff; sin limitaciones ni restricciones para nadie en
ella). En el resto de salas: silencio de 1 minuto a quien escriba en
ráfaga, con nota de advertencia visible que diga que no debe escribir
tan rápido y que el silencio dura 1 minuto; tope de caracteres por
mensaje (parámetro delegado a Muse); anulación del envío de
teléfonos, SSN, DNI, RUT o cualquier número de identificación
personal. Exentos en todas partes: el dueño, el Staff, Nova e
Ingeniería («tú, el staff, Nova y yo no debemos ser limitados»).

## Parámetros elegidos (ajustables; viven en la migración v1.43)

| Regla | Valor | Por qué |
|---|---|---|
| Ráfaga | **5 mensajes en 15 s** → silencio de **1 min** | «Escribir cada 15 s» se interpreta como ráfaga: 5 mensajes en una ventana de 15 s es inundación; una conversación normal (2–3 mensajes cortos seguidos) no lo gatilla. |
| Tope de caracteres | **500 por mensaje** | Generoso para chat (lo típico es <200) e impide muros de texto que inundan la sala. |
| Datos de identificación | envío **anulado** | Teléfonos (corridas de ≥9 dígitos con o sin +, espacios, puntos, guiones o paréntesis), SSN (`NNN-NN-NNNN`), RUT con dígito verificador válido (con puntos `12.345.678-9` o `12345678-9`, validado con módulo 11) y DNI español con letra válida. El RUT/DNI se validan para no bloquear números inocentes de 8 dígitos. |

## Cómo se implementa (todo en el servidor; la app no se puede saltar)

Migración **v1.43** (`supabase/schema_v1_43_antispam.sql`). La
liberación de Cine juntos, que esperaba usar el número v1.43, pasa a
ser la **v1.44** cuando se ejecute.

- `antispam_exempt(room, uid)`: verdadero si la sala es Ayuda, si el
  rol global es staff/owner, o si el uid es Nova, UNO o Ingeniería.
- `antispam_guard()` (BEFORE INSERT en `room_messages`, solo
  `kind='text'`): si no hay exención y el mensaje supera los 500
  caracteres → excepción `ANTISPAM_TOO_LONG`; si contiene datos de
  identificación → excepción `ANTISPAM_ID_DATA`. La app traduce esas
  dos señales a notas amables («no se envió: …»); el mensaje nunca
  llega a la sala.
- `antispam_burst()` (AFTER INSERT): cuenta los mensajes del autor
  en la sala en los últimos 15 s; al llegar a 5 aplica el silencio
  reusando la infraestructura de moderación existente
  (`room_members.muted_until` = ahora + 1 min — la política de la
  tabla ya bloquea la escritura de los silenciados y la app ya
  muestra el banner «Estás silenciado… hasta las HH:MM» e inhabilita
  el campo), inserta en la sala el aviso del sistema `mod:spam`
  («⚠️ No escribas tan rápido: silencio de 1 minuto por inundar la
  sala»), deja una notificación al autor (`antispam_mute`) y avisa al
  equipo (`notify_moderation`, acción `auto_mute_spam`).
- `link_guard()` (v1.22/v1.40) se redefine con las mismas dos
  exenciones nuevas (Ayuda y los uid de Nova/UNO/Ingeniería): la
  guarda de enlaces es parte de las restricciones y Ayuda queda
  fuera; el resto de su comportamiento no cambia.

## Alcance y límites honestos

- Solo **salas** (`room_messages`). Los **privados (DM) quedan
  fuera por orden expresa de Mario (2026-12-05, 17:47 PT): «el
  sistema anti spam tampoco debe afectar los privados»**. Son
  conversación 1:1, no una sala que inundar.
- Centinel no cambia: sigue analizando todos los mensajes.
- UNO no cambia: su ventana de 5 min es su propio diseño de bot, no
  el sistema anti-spam de usuarios.
- Nova en Ayuda: se retiran su tope de 1 respuesta/minuto, el
  enfriamiento de 30 s por usuario y el tope de 20 respuestas/hora
  (despliegue 13 de host-ai). Quedan solo salvaguardas internas que
  no limitan a ningún usuario: máximo 5 respuestas por pasada (el
  resto se responde en la pasada siguiente, por evento o por el cron
  de 1 min que sigue como red de seguridad) y la idempotencia.
- Un número de 8 dígitos «pelado» (sin dígito verificador ni letra)
  no se bloquea: es indistinguible de un número inocente. Con
  guion/dv o letra válidos, sí.

## Corrección v1.44 (batería en vivo, 2026-12-05)

Primera batería: 17/19. La ráfaga creaba la nota «mod:spam» y la
notificación, pero el silencio no quedaba aplicado. Causa raíz: el
disparador `freeze_member_sanctions` (v1.11, anti auto-promoción)
revierte las sanciones cuando `auth.uid()` es el dueño de la fila;
dentro de `antispam_burst` (security definer) `auth.uid()` sigue
siendo el autor de la ráfaga — el único caso actor = sancionado
del sistema. Corrección (migración v1.44): el congelamiento solo
aplica con rol de sesión `authenticated` (la app); las funciones
del servidor corren como `postgres` y no se congelan. La
liberación de Cine juntos pasa a ser la migración v1.45.
