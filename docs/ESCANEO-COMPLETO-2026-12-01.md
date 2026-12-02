# ONEchat — Escaneo completo (1 dic 2026)

**Estado: escaneo leído del código en GitHub, 1 dic 2026, 20:36-20:40 hora local. Complementa, no sustituye, la Guía de continuidad del 29 nov 2026. No contiene contraseñas ni claves secretas.**

Fuentes: repos `onechat-support/onechat` (ref 7cacdf02e4681c11447cb251d91cc915d17f9b53) y `onechat-support/onechat-support.github.io` (ref cb4fe694fd025cc3ccca710915cec48ed88fff9d). Verificación en vivo del sitio y del health-check, 1 dic 2026 20:32-20:34.

## 1. Versiones actuales

- App Flutter: **v2026.12.01.8** (`app/lib/config.dart`), pubspec `2026.12.01+17`, SDK Dart ^3.14.0, `supabase_flutter ^2.18.3`.
- Base de datos: **migración v1.38** (la guía cerraba en v1.29, app v2026.11.28.1).
- Supabase: proyecto `onechat`, ref `jsdyoqmgdkqlkucebjmt`, región us-east-1, URL `https://jsdyoqmgdkqlkucebjmt.supabase.co`, plan Free en la guía.
- Sitio: `getonechat.com`, GitHub Pages, repo `onechat-support.github.io`, rama principal, CNAME `getonechat.com`. `web/` en el repo de la app es espejo del repo del sitio.
- Early Access desde el 23 nov 2026, Fase Alfa. En vivo 1 dic: 30 salas abiertas, 15 errores encontrados / 15 resueltos, 17 mejoras en prueba, 0 usuarios en línea en el momento de la medición.

## 2. Arquitectura

Flutter, un solo código Dart para Android, iOS y web. Backend Supabase (Postgres + Auth + Realtime + Storage + Edge Functions + pg_cron/pg_net). Sitio estático en GitHub Pages + chat Flutter Web en `/chat/`. La privacidad vive en la base (RLS), no en la app. La clave `service_role` jamás va en el cliente; URL y clave publishable son públicas por diseño según `config.dart`.

## 3. App Flutter — `app/lib/` (35 archivos)

Arranque en `main.dart`: inicializa Supabase, luego `initKeepConnected()`, `SessionGate` (sin sesión → Welcome; con sesión y perfil → `entryCheck()` → Home; sesión sin perfil → NicknameSetup o cierre de sesión anónima huérfana). Compuerta de versión v1.30 solo en nativo, fail-open en web.

`services.dart` (2.101 líneas, clase `OnechatService`) es la capa de datos de toda la app. Tablas usadas: profiles, notifications, direct_messages, room_members, room_messages, conversations, favorites, dm_reactions, gallery_photos, rooms, blocks, gallery, whispers, conversation_members, games, game_records, cine_sessions, nickname_reservations, platform_bans, connection_log, mod_actions, reports, reports_center, user_achievements, user_stats. Bucket Storage: `gallery`. 38 RPC llamadas, entre ellas `dashboard_global`, `dashboard_services`, `convert_to_group`, `invite_to_group`, `game_invite`, `cine_invite`, `evaluate_achievements`, `claim_registered_nickname`, `app_version_policy`.

Realtime: canales `room-messages-<roomId>`, `room-whispers-<roomId>`, `dm-<conversationId>`, `dm-inbox-<uid>`, `dm-nudges-<uid>`, `dm-reactions-<conversationId>`, `game-<gameId>`, `cine-<sessionId>`, `notif-<uid>`, más presencia `room-presence-<roomId>` y `dm-presence-<conversationId>`.

Auth: invitado anónimo (`enterAsGuest`, nickname 3-20, `^[A-Za-z0-9_]{3,20}$`), registro por correo con confirmación, inicio con correo+contraseña, inicio por nickname vía Edge Function `login-with-nickname` (el correo nunca se expone al cliente). `entryCheck()` invoca `log-visit` (Destierro: cuenta+dispositivo+IP, fail-open si falla la red).

Salas: `chat_page.dart`, `home_page.dart` (pestañas Salas / Status / Perfil), `rooms_host.dart`. General es la sala de entrada; la sala del país se autoabre por IP resuelta en el servidor. Moderación en sala es de servidor (triggers), no del cliente: Centinel aparece 0 veces en `chat_page.dart`.

Privados: `dm_pages.dart` (2.649 líneas, el archivo mayor). 1:1 con reacciones (v1.36, 6 emojis), zumbido, notas de voz, Gato y Cine juntos solo 1:1. Privados grupales v1.38: botón «Invitar a esta conversación», convierte el 1:1 en grupo en el lugar conservando historial, invitación con aceptación, tope 12 miembros validado en servidor, creador renombra/expulsa, cualquiera invita/sale, si sale el creador la creación pasa al miembro más antiguo.

Juegos: Gato 1:1 (`games`, `game_records`, RPC game_*). Cine juntos: 15 películas gratis y legales de dominio público/Creative Commons en YouTube, verificadas 27 nov 2026, reproductor `youtube_player_iframe`, sesiones en `cine_sessions`.

Galería: bucket `gallery`, tabla `gallery_photos`, límite 3 fotos gratis impuesto por servidor.

Insignias: `achievements.dart`, v1.37, 18 insignias automáticas (Pionero y Primera Generación limitadas; Constante, Veterano, De la Casa, Rompehielos, Conversador, Alma de la Sala, Viajero, Ciudadano del Mundo, Con Estilo, Estrella de Galería, Primer Gato, Campeón del Gato, Cinéfilo, Anfitrión, Guardián, Zumbador). El servidor guarda clave y fecha en `user_achievements`, contadores en `user_stats`.

Mantenerse conectado: `keep_connected.dart`, v2026.12.01.8, preferencia del aparato, arranca apagada. Pantalla despierta en toda la app; en Android servicio en primer plano con notificación «ONEchat · Conectado»; en web solo Wake Lock con pestaña visible.

## 4. Supabase — migraciones v0 a v1.38

Base v0 (`schema.sql`) + políticas v1 + migraciones v1.1 a v1.38. No hay archivo `schema_v1_23` en el listado. Resumen por etapas: v1.1-1.5 base y nicknames; v1.6 susurros; v1.7 moderación; v1.8-1.10 salas; v1.11 seguridad; v1.12-1.13 Gato; v1.14 IP / `connection_log`; v1.15 Destierro (`platform_bans`); v1.16 Galería; v1.17 reportes; v1.18-1.19 Centinel; v1.20 auditoría de seguridad (correo no legible por API); v1.21 eliminar cuenta; v1.22 Beta (enlaces terceros, `link_guard`); v1.24 Cine; v1.25 limpieza y purga cada 3 h; v1.26 privados efímeros; v1.27-1.28 zumbido; v1.29 paneles (`dashboard_global`, `web_visits`).

Después de la guía, 30 nov - 1 dic 2026:
- v1.30 `version_gate`: compuerta de versión mínima APK, tabla `app_policy`, RPC `app_version_policy()`, fail-open.
- v1.31 `host_bot`: UNO Fase 1, tablas `bot_state`, `bot_greetings`, `bot_actions`, pg_cron `host-bot-1min`. Solo General y Ayuda, bienvenida una vez, comandos `!ayuda`, `!reglas`, `!salas`, `!cine`, `!app`, rompehielos con silencio 10 min, 08:00-23:00 Pacífico. Nunca sanciona ni modera.
- v1.32 `servicios`: panel Estado de servicios, tabla `service_checks`, RPC `dashboard_services()`, pg_cron `health-check-15min`. Nace de dos incidentes del 30 nov: registro por correo caído 3 días (plantilla truncada) y UNO mudo ante `!app` por el filtro anti-enlaces.
- v1.33 `reclamo_registrado`: registrada que reclama su nick ocupado por su propio perfil invitado (caso `_Piciosa_`).
- v1.34 `dueno_sala`: traspaso de propiedad de sala.
- v1.35 `dos_duenos`: hasta dos dueños por sala (`rooms.owner2_uid`).
- v1.36 `reacciones_dm`: reacciones en privados, una por mensaje.
- v1.37 `logros`: 18 insignias, `user_achievements`, `user_stats`, `evaluate_achievements()`.
- v1.38 `privados_grupales`: grupos en privados, tope 12, `conversation_members`, `group_invites`, mensajes de sistema.

Centinel (v1.18, v1.18b, v1.19): tablas `safety_patterns`, `safety_signals`, `safety_alerts`, `safety_holds`; funciones `safety_normalize`, `safety_analyze`, `safety_review`; triggers `trg_safety_room`, `trg_safety_dm`, `trg_safety_whisper`; niveles 1-3, congelamiento automático solo ante señal A o C+D en 1:1. `centinel_mitigated_count()` solo devuelve conteo agregado de alertas Nivel 3. `link_guard` (v1.22): enlaces de terceros en salas no se publican, autor silenciado con escalera 5 min / 30 min / 2 h / 24 h, sin baneo automático.

Edge Functions (7): `delete-account`, `health-check`, `host-bot`, `log-visit`, `log-web-visit`, `login-with-nickname`, `translate` (MyMemory, gratuito, sin clave).

pg_cron: `host-bot-1min` cada minuto, `health-check-15min` cada 15 min, `onechat-purge-messages-3h` cada 3 h. Todos por pg_net con la clave publishable.

Health-check: `auth` (GET /auth/v1/health → 200), `website` (getonechat.com y /chat/ → 200), `bot_uno` (latido `last_run` en `bot_state`, online <3 min), `email_signup` solo cada 6 h con registro canario real (`onechat.support+canary@gmail.com`, nickname `CanarioSalud`, se borra de inmediato); si no tocan las 6 h devuelve `"skipped"`. Verificado en vivo 1 dic 20:34: `{"ok":true,"auth":true,"website":true,"bot_uno":true,"email_signup":"skipped"}` (HTTP 200).

## 5. Web — getonechat.com y /chat/

Portada estática + JS en línea (`index.html`, 19.711 bytes). Héroe con iframe a `chat/` («Sala General — ONEchat en vivo»). Las cifras de Early Access se actualizan a mano en el HTML. Las salas se cargan desde Supabase (`rooms`, `name, kind`) y todas enlazan a `chat/` sin parámetro de sala: clicar «México» no preselecciona México. Presencia: `profiles.last_seen_at` últimos 6 min. Centinel: RPC `centinel_mitigated_count`.

`/chat/` es Flutter Web compilado (`main.dart.js` 3,6 MB, no descompilado; lógica verificada desde el fuente Dart). Shell `chat/index.html` con `<base href="/chat/">`, sin claves ni lógica Supabase en el HTML. Arranque igual que la app: Supabase.initialize, `initKeepConnected()`, `SessionGate`. La compuerta de versión v1.30 no corre en web. Sala General por slug `general`, sala del país por IP en `entryCheck()`.

Invitado vs registrado: pantalla unificada pide solo nickname; `nickname_status` devuelve `registered` / `guest` / `free`. Invitado: sesión anónima + perfil `is_guest: true`. Registro: `auth.signUp` con `emailRedirectTo: https://getonechat.com/chat/`. Login por nickname vía `login-with-nickname`. Salida: borra notificaciones e historial de privados; invitado borra su perfil y libera el nickname.

Sitio, sesión anónima de lectura (`assets/site.js`): `ensureSession()` crea sesión anónima solo para leer lo público. Cada visita hace POST a `log-web-visit` (solo conteos por origen, sin IP ni datos personales).

**Modo dev: no existe.** No hay modo dev, panel de debug, flag `?dev`, ni modo test en el código web leído. Cero `kDebugMode`, cero `isDev`/`devMode`, cero `print(`. Solo: `debugShowCheckedModeBanner: false` en `main.dart`, un `debugPrint` en `evaluateAchievements`, y dos `console.warn` de la plantilla Flutter en el service worker. El build de `/chat/` es release, sin sourcemaps de Dart visibles.

Inconsistencia encontrada: `services.dart` `recoverPassword` usa `redirectTo: 'https://onechat-support.github.io/onechat/'` (URL legacy), mientras `registro.html` usa `https://getonechat.com/chat/`. No verificado si la recuperación funciona con ese redirect.

## 6. Verificación en vivo (1 dic 2026, 20:32-20:34)

- Sitio y `/chat/` cargan (200), sin errores visibles. Formularios de registro e inicio de sesión cargan, no se enviaron.
- 30 salas listadas en portada: Argentina, Bolivia, Brasil, Canadá, Chile, Colombia, Costa Rica, Cuba, República Dominicana, Ecuador, Europa, Guatemala, Honduras, México, Nicaragua, Panamá, Perú, Puerto Rico, Paraguay, El Salvador, Estados Unidos, Uruguay, Venezuela, Pasiones, Encuentros, Hot (+18), Debates, Amistad, Ayuda y General.
- Mensajería en tiempo real dentro de `/chat/` no verificada sin entrar con un nickname (eso une al chat en vivo).
- Supabase responde; health-check 200 como arriba. Panel interno de Supabase, Porkbun, Zoho y Brevo no verificados por separado (sin conector); el dominio carga y los correos de confirmación de ONEchat llegaron el 1 dic, así que el correo está enviando.

## 7. Accesos al 1 dic 2026

- Gmail conectado: djserver22@gmail.com y onechat.support@gmail.com.
- GitHub conectado como onechat-support, acceso verificado a ambos repos.
- Google Drive conectado, cambiado a onechat.support@gmail.com a petición de Mario. Ese Drive contiene un solo archivo: `ONEchatMasterPlan`, Doc de Google creado 6 jun 2026, vacío. La copia de la guía del 29 nov quedó guardada en el Drive de djserver22.
- Supabase: sin conector en Muse; lo verificado es código en GitHub + health-check público. Las migraciones v1.30-v1.38 existen en el repo; no se confirmó desde aquí que cada una esté aplicada en la DB viva.
- Bóveda: sin accesos guardados en esta cuenta.

## 8. Regla vigente

Mario ("Zeeth") aprueba personalmente todo gasto, toda publicación externa y todo cambio de alcance.
