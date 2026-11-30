# ONEchat — Guía de continuidad y administración de la plataforma

**Fecha de este punto de control:** 29 de noviembre de 2026
**Versión de la app al cierre:** v2026.11.28.1
**Última migración de base de datos al cierre:** v1.29
**Propietario y máxima autoridad:** Mario Valdés, cuenta «Zeeth» dentro de la plataforma

## 0. Propósito y cómo usar esta guía

Esta guía es el punto de control («save») completo del proyecto ONEchat. Su propósito es la continuidad: si Muse, el asistente que construyó y opera la plataforma, dejara de funcionar, otra inteligencia artificial o un técnico humano debe poder tomar el control con solo este documento y los archivos del proyecto, sin depender de memoria externa.

Qué contiene: qué es ONEchat hoy, dónde vive cada pieza, cómo está construida la aplicación, cómo se compila y se publica, cómo se modera y se mide, qué cuentas administran qué servicio, qué rutinas se ejecutan solas, cómo actuar ante incidentes y qué decisiones están pendientes y NO deben tomarse sin la orden del dueño.

Reglas de lectura:

- Los datos de esta guía están verificados contra las fuentes del proyecto (código, migraciones, documentación interna) a la fecha de cierre. Si algo no consta en las fuentes, se marca como «no documentado» en vez de suponerse.
- Ningún secreto vive en esta guía: no hay contraseñas, claves secretas ni tokens. Donde un acceso sea necesario se indica qué cuenta o servicio es y que la credencial la custodia el dueño en su bóveda segura.
- La documentación detallada por tema vive en la carpeta `docs/` del repositorio; la sección 15 indexa cada documento para saber dónde profundizar.
- La guía anterior, `docs/MANUAL-ADMINISTRACION.md` (24-11-2026), sigue siendo útil como manual operativo de moderación diaria, pero varias de sus partes quedaron superadas por el trabajo posterior (paneles, cuenta web, Destierro, Centinel). Ante cualquier diferencia, manda esta guía y, en última instancia, manda el sistema en vivo.

**Regla de oro (innegociable):** el dueño, Mario («Zeeth»), aprueba personalmente todo gasto, toda publicación externa (redes sociales, tiendas, comunicados) y todo cambio de alcance del proyecto. Quien opere la plataforma en su nombre no gasta, no publica y no amplía el alcance sin su aprobación expresa.

## 1. Qué es ONEchat hoy

- **Visión:** una app social de chat por salas, en el espíritu de los chats clásicos (MSN, IRC, LatinChat) con estándar moderno: salas públicas por país y tema, mensajes privados, susurros, presencia, perfiles con Galería, moderación completa y juegos en los privados. El documento fundacional es el «Documento Maestro v1.0» del dueño (copia en `~/workspace/projects/onechat/ONEchat-documento-maestro-v1.md`).
- **Estado:** acceso anticipado (Early) en fase alfa, abierto a un grupo pequeño de testadores. La píldora «Early Access • Fase Alfa» forma parte del logo oficial y del panel «Early en cifras» de la portada web (panel temporal: se retira cuando el dueño declare cerrado el Early).
- **Direcciones oficiales:**
  - Sitio y portada: https://getonechat.com
  - Chat (ruta canónica): https://getonechat.com/chat/
  - Chat (ruta heredada, sigue activa): https://getonechat.com/onechat/
  - Registro web: https://getonechat.com/registro.html
  - Mi cuenta (web): https://getonechat.com/cuenta.html
  - Comunidad: https://getonechat.com/comunidad.html
  - Eliminar cuenta (URL a declarar en Google Play): https://getonechat.com/eliminar-cuenta.html
  - Correo de contacto público: support@getonechat.com
- **Cifras clave al 2026-11-28** (panel de control global, datos reales): 39 usuarios en total (3 con cuenta registrada y 36 invitados, casi todos testadores del alfa), 81 conexiones en los últimos 7 días, conexiones desde Estados Unidos (mayoría) y Chile.
- **Salas:** 30 exactas (detalle en la sección 3).
- **Identidad visual:** turquesa #00C2A8 (principal), azul #4F8CFF (secundario), fondo oscuro #121212. Colores de aviso y rol: mención #FF5252, susurro #B388FF, favorito #FF6B6B, moderador #FFB74D, dueño de sala #FFD54F, Staff #00E5C4.
- **Logo oficial:** wordmark blanco sobre degradado (archivos en `~/workspace/projects/onechat/design/`): `logo_solo_letras.png` (solo letras, transparente), `logo_con_pildora.png` (letras + píldora «Early Access • Fase Alfa», elegido por el dueño) y `logo_letras_oscuras.png` (versión para fondos claros).

## 2. Mapa de infraestructura

### 2.1 Supabase (base de datos, autenticación, tiempo real y funciones)

- Organización «ONEchat», proyecto «onechat», referencia **jsdyoqmgdkqlkucebjmt**, región us-east-1.
- URL pública: https://jsdyoqmgdkqlkucebjmt.supabase.co
- Plan: **Free** (US$0). El plan Pro cuesta US$25/mes y aún no se ha contratado; el dueño lo evaluará cuando el volumen lo justifique (en el plan Free las consultas tardan ~0,4–1,2 s: es el costo conocido del alfa, no un fallo).
- La clave «publishable» (pública por diseño) vive en el cliente; la seguridad la impone la base de datos (RLS y permisos), no el secreto de esa clave. La clave secreta **service_role** jamás sale del panel de Supabase: no está en la app, ni en la web, ni en el repositorio; las Edge Functions la leen del entorno del servidor.
- El ingreso al panel de Supabase se hace con la cuenta de GitHub «onechat-support» (SSO de GitHub).
- SMTP propio activado: Supabase Auth envía a través de Brevo (ver 2.4) con remitente «ONEchat <support@getonechat.com>» y límite de Auth elevado a 300 correos/hora.

### 2.2 GitHub (código y publicación web)

- Cuenta: **onechat-support**.
- Repositorio de la app: `onechat-support/onechat` (público). Rama `gh-pages`: la compilación web que sirve la ruta heredada /onechat/. La rama principal del repositorio remoto guarda el respaldo del código.
- Repositorio del sitio: `onechat-support/onechat-support.github.io` (rama `main`): sirve getonechat.com completo (portada, páginas y el chat bajo /chat/).
- El repositorio local (`~/workspace/projects/onechat/`, rama local `master`) **no tiene remoto configurado**: los commits son locales y la publicación se hace con los scripts del proyecto (sección 6), que usan la API de Git de GitHub con la credencial de la conexión segura (el script nunca ve ni imprime la credencial).
- GitHub Pages sirve ambos sitios; el certificado HTTPS de getonechat.com es de Let's Encrypt (vence el 2027-02-22, renovación automática de GitHub Pages).

### 2.3 Dominio getonechat.com (Porkbun)

- Registrado en Porkbun, cuenta **onechatsupport**, US$11,81/año. La verificación ICANN y el correo de respaldo están confirmados (tema cerrado el 2026-11-26; no volver a pedirlos).
- Registros clave del DNS (18 registros en total al cierre):
  - 4 registros A en la raíz (@) hacia las IP de GitHub Pages y CNAME `www` hacia onechat-support.github.io (www y http redirigen 301 al dominio raíz con https).
  - TXT de verificación de Google Search Console (propiedad de dominio verificada).
  - TXT `zoho-verification` (dominio verificado en Zoho el 2026-11-26).
  - Registros de autenticación de Brevo: TXT `brevo-code`, CNAME `brevo1._domainkey` y `brevo2._domainkey`, TXT `_dmarc` con política p=none.
  - Correo Zoho: MX `mx.zoho.com` (10), `mx2.zoho.com` (20) y `mx3.zoho.com` (50); SPF `v=spf1 include:zohomail.com ~all`; DKIM en el TXT `zmail._domainkey`.
- **DKIM verificado el 2026-11-29 (tema cerrado):** el valor publicado no era el de Zoho (le faltaban dos caracteres: una «S» tras «...WTHPoE6» y una «r» tras «...GkIQ7», 232 frente a 234 caracteres). Se corrigió el TXT en Porkbun con el valor exacto de Zoho, propagó, y Zoho mostró «El selector DKIM se ha verificado correctamente» (selector zmail «Verificado», dominio «Completado»). MX, SPF y DKIM están los tres verificados.
- El dueño autorizó a su asistente a gestionar el DNS de este dominio; las compras, renovaciones y transferencias de dominios las hace solo el dueño.

### 2.4 Correo corporativo (support@getonechat.com)

Arquitectura de costo cero, elegida por el dueño:

- **Buzón (recepción):** Zoho Mail Free, organización «ONEchat». Buzón support@getonechat.com (nombre visible «ONEchat Support»). Administración con la cuenta onechat.support@gmail.com; superadministrador del dominio: onechat@getonechat.com. La contraseña del buzón support@ la conoce solo el dueño (decisión suya: no está en la bóveda; se puede restablecer desde la consola de administración de Zoho).
- **Envío transaccional:** Brevo (plan gratuito, 300 correos/día), cuenta con ingreso Google de djserver22@gmail.com, organización «ONEchat». Dominio getonechat.com autenticado en Brevo y remitente «ONEchat <support@getonechat.com>» verificado. Supabase Auth usa Brevo como SMTP (smtp-relay.brevo.com, puerto 587). Existen dos claves SMTP de Brevo y solo una está configurada; borrar la sobrante es decisión pendiente menor del dueño.
- **En Gmail:** la cuenta onechat.support@gmail.com tiene «Enviar como» verificado con el alias «ONEchat <support@getonechat.com>» (SMTP de Zoho, smtp.zoho.com:587, TLS, tratar como alias). La recepción NO llega a Gmail (Zoho no reenvía en el plan gratuito y Google eliminó el lector POP3 en enero de 2026): el correo entrante se lee en el webmail de Zoho o en la app Zoho Mail de iPhone con push (elegida por el dueño y probada el 2026-11-27).
- **Firma:** las cinco plantillas de correo de Supabase Auth llevan la marca (cabecera oscura con el logo en https://getonechat.com/assets/logo-onechat.png, firma con support@ y getonechat.com), verificado en un correo real. La firma del buzón Zoho es solo texto (decisión del dueño).
- **Traducción de mensajes:** servicio MyMemory (gratuito, 10.000 caracteres/día), llamado desde la Edge Function `translate`. La cuenta de DeepL existe pero no tiene plan activo ni clave API; el dueño eligió MyMemory.

### 2.5 Redes sociales y presencia pública

- **Instagram:** tres cuentas vinculadas en el Centro de cuentas de Meta del dueño: **@get.onechat** (oficial de ONEchat, configurada como empresa: nombre «ONEchat | Chat gratis por salas», bio aprobada, foto con el logo oficial, pública, enlace web a getonechat.com y dos enlaces en la bio: «Entra ahora!» y «Entra al chat»), @m.valdesur (personal del dueño) y @zeeth_ptp (profesional del dueño). El 2026-11-28 se publicaron los **tres primeros Reels** de @get.onechat (presentación, spot «2007 → 2026» v5 y video de rangos vertical), todos aprobados por el dueño y verificados en la cuenta. Pendiente que solo el dueño puede hacer en la app de Instagram: fijar la **categoría** de empresa (sugeridas: «Aplicación» o «Sitio web») y el **correo de contacto** support@getonechat.com.
- **Facebook:** cuenta personal del dueño (Mario Valdes). Administra las páginas CarloversChile y Amphetamine Store. La antigua fanpage gamer ZeethGames («Zeeth», 119 seguidores, ID 940657572659306) sigue pública pero fuera de su control desde el hackeo de 2024 (ver sección 11.3).
- **Google:** propiedad de dominio de getonechat.com verificada en Search Console; portada, /comunidad.html y /chat/ indexadas (rastreadas el 2026-11-27) y el sitio ya recoge impresiones en resultados desde el 2026-11-27. IndexNow está activo (archivo de clave en la raíz del sitio web: `b02638a0672d3b156adeac58b85aed1e.txt`).
- **Alerta GitGuardian (falsa alarma, 2026-11-27):** un aviso marcó como «token expuesto» la clave publishable de Supabase en el repositorio público del sitio. Es pública por diseño; la clave service_role no está en el repositorio. Nada que rotar. Quedó ofrecido al dueño marcarla como falso positivo en el panel de GitGuardian; no ha respondido.

## 3. Arquitectura de la app

### 3.1 Tecnología y entorno

- **Flutter en código** (no FlutterFlow), una sola base Dart para web (hoy), Android e iOS. SDK de Flutter 3.50.1 instalado en `~/dev/flutter` (agregar `$HOME/dev/flutter/bin` al PATH para compilar).
- Detalle de esta instalación de Flutter: los imports de material usan `package:material_ui/material_ui.dart`. El widget raíz es `OneChatApp`; los temas se construyen con `buildOneChatDarkTheme()` y `buildOneChatLightTheme()` y los colores viven en `OneChatColors` (la constante del dueño de sala es `roomOwner`).
- Código en `~/workspace/projects/onechat/app/lib/`. Archivos clave:
  - `config.dart`: configuración pública (URL de Supabase, clave publishable, URL del sitio) y el **sello de versión** `AppConfig.appVersion` (hoy `2026.11.28.1`), visible al final de la pestaña Perfil. Subir este sello en cada publicación: es la forma de saber qué copia está ejecutando un navegador.
  - `main.dart`: arranque; captura el modo recuperación de contraseña antes de inicializar Supabase.
  - `services.dart`: la capa de servicios completa (acceso, perfiles, mensajes, moderación, juegos, cine, paneles). La constante **`profileColumns`** define las columnas públicas de `profiles` que se pueden leer (ver la regla crítica de la sección 4.3).
  - `strings.dart`: todos los textos de la interfaz en español e inglés, con la función `t(key, {name: value})`. **Regla de tipos: los valores de reemplazo deben ser String; pasar un entero rompe la compilación.**
  - `theme.dart`: temas oscuro/claro y el tema nostálgico «Mensajero 2000» (`buildMessengerTheme()`), con el notificador `appSkin`.
  - `home_page.dart`: pantalla principal con las cinco pestañas y el botón HUD de Ayuda para Staff.
  - `rooms_host.dart`: contenedor de salas abiertas (pestañas + PageView, máximo 6 salas abiertas, apertura automática de la sala del país por IP una vez por sesión sin salir de General).
  - `chat_page.dart`: la sala de chat (mensajes, susurros, avisos del sistema, botón de reportar, icono de panel de sala).
  - `dm_pages.dart`: privados 1:1, juego del Gato, zumbidos y Cine juntos.
  - `dashboard_pages.dart`: panel de control global y panel por sala (sección 9).
  - `report_pages.dart`: formulario y centro de reportes y código de conducta (sección 8).
  - `user_sheet.dart`: ficha de usuario (perfil, Galería, acciones de moderación, Destierro).
  - `welcome_page.dart`, `auth_pages.dart`: bienvenida, acceso, registro, recuperación y creación de nickname.
  - `revoked_page.dart`: pantalla «Acceso revocado» del Destierro.
  - `device_identity*.dart`: identidad de dispositivo (localStorage + cookie `oc_did` + huella FNV-1a).
  - `visit_source*.dart`: captura de referrer y dirección de entrada para el contador de origen.
  - `fx*.dart`: efectos web (reproductores de YouTube). **Advertencia:** en `fx_web.dart` no reintroducir cadenas `.then(...).catchError(...)`; la versión que funciona usa async/await (las cadenas truncaban el archivo al editarlo).
  - `cine_catalog.dart`: el catálogo de 15 películas gratuitas de Cine juntos.
  - `youtube_card.dart`: enlace de YouTube con título (oEmbed) que abre el reproductor flotante.

### 3.2 Configuración pública del cliente (config.dart)

- `supabaseUrl`: https://jsdyoqmgdkqlkucebjmt.supabase.co
- `supabasePublishableKey`: `sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-` (pública por diseño; la seguridad la impone RLS).
- `siteBaseUrl`: https://getonechat.com

### 3.3 Temas

- Modo oscuro y modo claro (campo `profiles.theme_mode`), más temas nostálgicos por `profiles.skin`. El único tema nostálgico construido es **«Mensajero 2000»** (homenaje evocativo al mensajero clásico, sin marcas registradas). La lista aprobada por el dueño para temas futuros, en orden: WhatsApp clásico, Winamp, ICQ, IRC/mIRC, Windows XP, Yahoo! Messenger, Skype clásico, Fotolog/MetroFLOG y BBM, siempre con nombres evocativos propios. No construir ninguno sin su orden.

### 3.4 Las 30 salas (salas v2)

Pestañas de la app: **General · Salas · Privados · Status · Perfil** (IndexedStack). Estructura de salas, agrupada por secciones:

- **General** (categoría propia, sin dueño): es la primera pestaña y la app entra directamente conversando aquí. Moderan los moderadores; el poder de nombrar moderadores es solo del Staff y los administradores.
- **Plataforma:** solo **Ayuda** (sin dueño, atendida por el Staff; id de sala a755b610-5c1f-4d35-92a5-0f9625962159).
- **Latino:** 20 salas, una por país (incluye Chile, recreada).
- **Norteamérica:** Estados Unidos y Canadá.
- **Europa:** una sola sala continental.
- **Temáticos:** Amistad, Encuentros, Debates, Pasiones y Hot (+18).

Todas las salas con dueño están a nombre de Zeeth como dueño inicial. La tabla `rooms` tiene columnas id, slug, name, kind, country, owner_uid, welcome_msg, category y sort (no tiene columna de descripción).

### 3.5 SessionGate y flujos de acceso

- `SessionGate` decide qué pantalla mostrar según la sesión: bienvenida, creación de nickname o la pantalla principal. También ejecuta el control de entrada (`services.entryCheck()`, que registra la visita y verifica el Destierro) al restaurar sesión; `HomePage` lo ejecuta además en cada entrada fresca.
- **Invitado:** entra solo con un nickname libre; su identidad persiste en el navegador. Si el nickname fue de un invitado inactivo por más de 15 minutos, un invitado que regresa puede reclamarlo (RPC `claim_guest_nickname`).
- **Registrado:** cuenta con nickname, correo y contraseña. La confirmación es por correo y el perfil se crea en el primer ingreso al chat con el nickname de los metadatos.
- **Ingreso por nickname:** la pantalla de bienvenida acepta nickname o correo. Con nickname, la app llama a la Edge Function `login-with-nickname`, que resuelve el nickname a su correo internamente (con la clave de servicio, sin exponerlo nunca al cliente) y devuelve la **sesión completa** de Supabase.
- **Sesiones sin perfil (lección del incidente del 2026-11-26, error n.º 9):** una sesión restaurada sin perfil ya no atrapa al usuario en la pantalla de nickname: SessionGate cierra las sesiones anónimas sin perfil y vuelve a la bienvenida, y para cuentas con correo muestra «Elige tu nickname» solo si el nickname sigue libre. **El ingreso debe mostrar siempre la pantalla buena con el logo.**
- **Recuperación de contraseña:** el enlace del correo llega con `type=recovery` en la URL; la app lo captura antes de inicializar Supabase (bandera global `startInRecovery`) y muestra la pantalla «Nueva contraseña». Nota: en `services.dart` quedó fijo un `redirectTo` de recuperación hacia la ruta heredada `https://onechat-support.github.io/onechat/` (línea ~159); es deliberado y no debe cambiarse sin entender el flujo completo.
- **Cierre de sesión e ingreso limpios:** al cerrar sesión y también al ingresar, la app invoca `clear_my_private_history()` (los privados son efímeros por diseño, ver sección 4) y borra las notificaciones propias.
- **Ojo en contraseñas:** los cinco campos de contraseña de la app tienen botón de mostrar/ocultar.


## 4. Base de datos

Motor: PostgreSQL de Supabase, con seguridad a nivel de filas (RLS) activa en todas las tablas. Las migraciones se aplican en orden desde el editor SQL del panel de Supabase; los archivos viven en `~/workspace/projects/onechat/supabase/`. Las Edge Functions viven en `supabase/functions/<nombre>/index.ts` y se despliegan desde el panel (sección 5).

### 4.1 Tablas principales y su función

- **profiles**: un perfil por usuario. Columnas clave: uid (clave primaria), nickname y nickname_lower (único), nickname_color, email (solo cuentas registradas; NO legible por la API desde v1.20), bio (máx. 160 caracteres en el editor), photo_url (foto principal; no ocupa cupo de Galería), is_guest, global_role (user, moderator, staff, owner), language, country, gender, birth_year, theme_mode, skin, profile_views, created_at, last_seen_at, y las de ajustes: show_in_directory, is_premium, conduct_accepted_at, dm_open, whispers_open, show_system_notices, sound_enabled, vibrate_enabled, nudges_open, nickname_changed_at.
- **rooms**: las 30 salas (ver 3.4).
- **room_messages**: mensajes de sala (room_id, sender_uid, sender_nickname, body, kind: text o system). Se purgan cada 3 horas.
- **direct_messages**: mensajes privados (conversation_id, sender_uid, body, kind: text, voice o nudge desde v1.27). Se purgan cada 3 horas y al cerrar sesión.
- **conversations**: parejas de privados (user_a menor que user_b, pareja única).
- **whispers**: susurros dentro de una sala (room_id, sender_uid, target_uid, body). Se purgan cada 3 horas.
- **room_members**: membresía y rol por sala (owner, moderator, member), con banned_at y muted_until.
- **mod_actions**: auditoría de moderación (actor_uid, target_uid, room_id, action, detail, created_at). Es la evidencia permanente de quién sancionó a quién.
- **notifications**: avisos de la pestaña Status (uid, kind, payload jsonb, read_at). Al cerrar sesión se borran las propias.
- **reports_center**: reportes del centro de reportes (error, usuario, abuso) con la evidencia capturada por el servidor y estado (new, review, resolved, dismissed).
- **reports**: tabla de reportes de la etapa inicial (histórica; el sistema vigente es reports_center).
- **platform_bans**: el Destierro (una fila por capa: account, device, ip; motivo obligatorio, quién lo aplicó, vencimiento y levantamiento).
- **connection_log**: registro de cada entrada al chat (uid, nickname, ip observada por el servidor, user_agent, country, device_id y huella desde v1.15, source y referrer desde v1.29). Lectura solo Staff/dueño. Se conserva deliberadamente como evidencia de seguridad (no se purga).
- **web_visits**: visitas a las páginas del sitio (page, source, referrer, created_at). Sin IP ni datos personales. Sin políticas RLS: solo escribe el servicio y solo se lee desde los RPC de paneles.
- **gallery_photos**: filas de la Galería (id, uid, url, created_at). Los archivos viven en el bucket de Storage `gallery`, en la carpeta propia de cada usuario (`<uid>/...`).
- **games** y **game_moves**: partidas del Gato 1 contra 1 y su historial de movimientos (la tabla games no lleva conversation_id; referencia a los dos jugadores).
- **game_records**: récord permanente por pareja de jugadores (victorias de A, victorias de B, empates), alimentado por un gatillo al terminar cada partida. Sobrevive a la purga de privados.
- **cine_sessions**: sesiones de Cine juntos (estado compartido de reproducción sincronizada).
- **favorites** y **blocks**: favoritos y bloqueos entre usuarios (el bloqueado no puede escribir privados ni susurros y sus mensajes se ocultan).
- **nickname_reservations**: reserva de nicknames de cuentas registradas.
- **subscriptions**: suscripciones de tiempo real y de Premium (estructura preparada; el sistema Premium completo es Etapa 6, pendiente).
- **link_infractions**: infracciones por enlaces externos en salas (alimenta la escalera de silencios, sección 8).
- **safety_patterns, safety_signals, safety_alerts, safety_holds**: las cuatro tablas de Centinel (sección 8.5). Solo legibles por Staff/dueño.

### 4.2 Migraciones v0 a v1.29 (una línea por migración)

Archivos en `supabase/` con prefijo `schema_`. Orden de aplicación: el numérico creciente.

- **v0** (`schema.sql`): esquema base, 16 tablas.
- **v1** (`schema_v1_policies.sql`): políticas RLS y publicación en tiempo real.
- **v1.1** (`schema_v1_1_grants.sql`): permisos (grants) de tablas.
- **v1.2** (`schema_v1_2_fixes.sql`): reclamo de nickname de invitado y ajustes.
- **v1.2.1** (`schema_v1_2_1_claim_coalesce.sql`): ajuste del reclamo de nickname.
- **v1.3**: nombre del remitente guardado en cada mensaje (sender snapshot).
- **v1.4**: estado del nickname.
- **v1.5**: permisos para las funciones de servidor (service_role).
- **v1.6**: Etapa 2 (privados y susurros).
- **v1.7**: Etapa 3 (moderación por servidor: roles y sanciones).
- **v1.8**: salas v2 (las 30 salas).
- **v1.9**: Sala General como pestaña propia.
- **v1.10**: control de leídos de la sala Ayuda (HUD de Staff).
- **v1.11**: seguridad — gatillos de congelamiento: un usuario no puede cambiarse su propio global_role ni quitarse sanciones editando su perfil.
- **v1.12**: juego del Gato en privados (RPC game_invite, game_respond, game_move, game_resign).
- **v1.13**: el aviso de invitación al Gato lleva el nickname de quien invita.
- **v1.14**: registro de IP de conexiones (tabla connection_log).
- **v1.15**: Destierro (platform_bans, identidad de dispositivo y huella en connection_log, funciones account_banned, apply_platform_ban, lift_platform_ban).
- **v1.16**: Galería (tabla gallery_photos, columna show_in_directory, is_premium congelado, gatillo enforce_gallery_limit: máximo 3 fotos si no es Premium; bucket `gallery`).
- **v1.17**: centro de reportes y código de conducta (reports_center, conduct_accepted_at, submit_report, resolve_report, my_power_status, accept_conduct).
- **v1.18**: Centinel fase B1 (tablas safety_* y el gatillo safety_analyze sobre las tres tablas de mensajes).
- **v1.18b**: los 103 patrones iniciales de Centinel.
- **v1.19**: contador público de Centinel (centinel_mitigated_count, solo agregado) y recuadro en la portada web.
- **v1.20**: auditoría de seguridad — grants por columna en profiles (el correo deja de ser legible), límite de velocidad de mensajes y endurecimiento asociado. Ver la regla crítica en 4.3.
- **v1.21**: eliminación de cuenta (purge_user_data; ojo: `revoke execute ... from public` también quita el acceso heredado de service_role, por lo que la función lleva un grant explícito a service_role).
- **v1.22**: integración Beta, lote servidor: columnas de privacidad (dm_open, whispers_open, show_system_notices, sound_enabled, vibrate_enabled, nickname_changed_at), tabla link_infractions y la guarda link_guard() antes de insertar en room_messages, guardas de privados y susurros (errores dm_closed y whispers_closed, con excepción de favoritos) y el RPC change_nickname (atómico, enfriamiento de 7 días).
- **v1.23**: RPC set_global_role (solo el dueño; no puede tocarse a sí mismo ni a otro dueño; audita en mod_actions). Nota: no hay archivo local de esta migración en `supabase/`; se aplicó desde el editor SQL. La función existe y la app la usa desde el panel «Equipo global» del Perfil.
- **v1.24**: Cine juntos (tabla cine_sessions y RPC cine_invite, cine_respond, cine_control, cine_end; acceso Premium o dueño/Staff).
- **v1.25**: columna country en connection_log, política para borrar las notificaciones propias, y el trabajo pg_cron `onechat-purge-messages-3h` (ver 4.4). La función log-visit pasó a v3 (detección de país).
- **v1.26**: clear_my_private_history() y tabla game_records con su gatillo de resultados.
- **v1.27**: zumbido (direct_messages.kind admite 'nudge').
- **v1.28**: interruptor de zumbidos (profiles.nudges_open y la guarda nudge_guard que rechaza con nudges_closed) y columna skin para los temas nostálgicos.
- **v1.29**: paneles y origen de visitas (columnas source y referrer en connection_log, tabla web_visits, RPC is_global_staff, dashboard_global, dashboard_my_rooms y dashboard_room; log-visit v4 y la nueva función log-web-visit).

La próxima migración libre es la **v1.30**.

### 4.3 REGLA CRÍTICA: los grants por columna de profiles (v1.20)

Desde v1.20, la tabla `profiles` tiene permisos de lectura **por columna**: el permiso original era a nivel de tabla, así que la corrección aplicada revoca el SELECT de tabla a los roles anon y authenticated y lo re-otorga solo para las 19 columnas públicas (sin email).

Consecuencias obligatorias para quien desarrolle:

- **Ninguna consulta contra `profiles` puede usar `*`** (ni `select=*` en REST ni `.select()` sin argumentos en el cliente), porque el retorno implícito de todas las columnas falla con el error 42501. Esto incluye las cadenas fáciles de olvidar: `insert(...).select()` y `update(...).select()`.
- En la app, toda lectura y todo retorno de escritura sobre profiles usa la constante **`profileColumns`** de `services.dart`.
- En páginas web que actualicen el perfil (cuenta.html), el PATCH se hace **sin** `Prefer: return=representation` (esa cabecera cae en la misma trampa de retorno completo; supabase-js no la envía y por eso la página funciona).
- **Tras cualquier cambio de permisos o RLS, probar siempre el flujo completo de usuario nuevo** (registrarse, crear el perfil, leerlo y publicar un mensaje), no solo los flujos de usuarios existentes. Lección del error n.º 9 (2026-11-26): la corrección v1.20 rompió la creación de perfiles nuevos durante horas porque `_createProfile` usaba `insert().select()` con retorno completo, y nadie lo detectó probando solo con usuarios viejos.
- Patrón relacionado ya cazado dos veces: las funciones auxiliares de chequeo que deben ver filas protegidas por RLS (por ejemplo, las de congelamiento de Centinel) deben ser `security definer` con `set search_path = public`; si no, la RLS oculta las filas al propio usuario evaluado y el chequeo no bloquea.

### 4.4 Purga automática de mensajes (pg_cron)

- Trabajo pg_cron **`onechat-purge-messages-3h`**: cada 3 horas borra el contenido de `room_messages`, `direct_messages` y `whispers`. Es una decisión de diseño (privacidad y costo), no un fallo: el historial de chat es efímero.
- Lo que la purga NO toca: la evidencia guardada en reports_center, las tablas safety_* de Centinel, mod_actions, game_records ni connection_log.
- Además, al cerrar sesión (y también al ingresar, como blindaje) la app invoca `clear_my_private_history()`: borra las conversaciones del usuario y, en cascada, sus privados y sesiones de cine. La conversación desaparece para ambos participantes.

### 4.5 RLS en términos generales

- Todas las tablas tienen RLS. Privados y susurros solo los leen sus participantes; las tablas sensibles (connection_log, platform_bans, mod_actions, reports_center, safety_*) solo las leen Staff/dueño o nadie desde el cliente (todo pasa por funciones de servidor que verifican el rol del llamante).
- La moderación nunca se ejecuta escribiendo tablas directamente desde el cliente: pasa por funciones del servidor que verifican el rol y dejan auditoría en mod_actions.
- Límite anti-spam global (v1.20): un gatillo rechaza el mensaje si el usuario ya envió **30 mensajes en los últimos 60 segundos** sumando salas, privados y susurros.
- Auditoría completa de lo verificado: `docs/AUDITORIA-SEGURIDAD.md` (33 controles en vivo, 2026-11-25).

## 5. Edge Functions

Las cinco funciones viven en `supabase/functions/<nombre>/index.ts` y se despliegan desde el panel de Supabase (Edge Functions). **Regla general: toda función llamada desde la app web debe manejar CORS**, incluida la respuesta a la verificación previa (OPTIONS) del navegador; su ausencia fue la causa raíz de un fallo de ingreso histórico. Las pruebas de acceso deben simular un navegador (con preflight OPTIONS), no solo un cliente API.

- **login-with-nickname** — Verify JWT: **desactivado** (debe funcionar antes de que exista sesión). Recibe nickname y contraseña, resuelve el nickname a su correo con la clave de servicio (el correo nunca sale al cliente), inicia sesión en Auth y devuelve la sesión completa. Invitado o credenciales inválidas: 401 invalid_credentials.
- **log-visit** (versión actual: v4) — La llama la app en cada entrada (SessionGate y HomePage) con la sesión del usuario. Registra la visita en connection_log con la IP observada por el servidor (cabecera x-forwarded-for; el cliente no puede falsificarla), detecta el país (caché en connection_log, luego ipapi.co, luego ip-api.com), clasifica el **origen** (sección 9) y verifica el Destierro en sus tres capas. La puerta es «fail-open»: si la función no responde, la app deja pasar y reintenta en la próxima apertura (se privilegia no dejar fuera a la comunidad sana por un corte de red).
- **log-web-visit** — Verify JWT: **desactivado a propósito** (baliza pública del sitio estático). Recibe página, referrer y dirección de entrada; clasifica el origen con la misma lógica que log-visit y guarda la fila en web_visits con la clave de servicio. No guarda IP ni datos personales.
- **translate** — Exige sesión válida (desde la corrección de la auditoría: sin JWT responde 401; los invitados también tienen sesión anónima y traducen normal). Traduce con MyMemory (gratuito, 10.000 caracteres/día); el parámetro `de=` con el correo del proyecto vive solo dentro de esta función y no es información pública de contacto.
- **delete-account** — Dos modos. Desde la app: JWT del usuario más su contraseña si es registrado (los invitados, solo con su sesión). Desde la web (eliminar-cuenta.html): nickname y contraseña sin sesión previa. Borra los archivos de la Galería del usuario, ejecuta `purge_user_data` y elimina el usuario de Auth. Detalle en `docs/ELIMINACION-CUENTA.md`.

## 6. Cómo compilar y publicar (procedimiento exacto)

### 6.1 Preparación

- Subir el sello de versión en `app/lib/config.dart` (`AppConfig.appVersion`, formato AAAA.MM.DD.N) antes de compilar.
- Verificación local previa: análisis de código sin errores y pruebas de API de lo tocado (las baterías de prueba del proyecto se corren con Python + curl contra la API REST usando la clave publishable; los perfiles de prueba se insertan siempre con nickname_lower y lista explícita de columnas).
- Entorno: `export PATH="$HOME/dev/flutter/bin:$PATH"` y trabajar en `~/workspace/projects/onechat/app`.
- Confirmar los cambios con commit en el repositorio local (rama `master`; el repositorio no tiene remoto: publicar no es hacer push, es ejecutar los scripts del paso 6.3).

### 6.2 Compilación (dos rutas, dos builds)

La app se sirve en dos rutas y cada una exige su propia compilación:

- Ruta canónica del sitio: `flutter build web --base-href /chat/`
- Ruta heredada: `flutter build web --base-href /onechat/`

**Advertencia crítica de orden:** la carpeta `app/build/web` contiene solo la ÚLTIMA compilación. El script del sitio (publish_site.py) toma el chat desde esa carpeta, así que **el sitio solo se publica cuando build/web contiene la compilación de /chat/**. Secuencia correcta de una publicación completa:

1. Compilar con `--base-href /chat/`.
2. Ejecutar `publish_site.py` (publica el sitio con el chat correcto bajo /chat/).
3. Compilar con `--base-href /onechat/`.
4. Ejecutar `publish_onechat.py` (publica la ruta heredada en gh-pages).

### 6.3 Los scripts de publicación

Viven en `~/workspace/custom-connectors/custom.github/bin/` y usan la API de Git de GitHub con la credencial de la conexión segura (nunca la imprimen):

- **publish_site.py**: publica todo el directorio `web/` del proyecto más la compilación del chat bajo `chat/`, en el repositorio `onechat-support/onechat-support.github.io` (rama main). **Debe incluir siempre `web/CNAME`** (con el dominio getonechat.com): si el CNAME se pierde, se pierde el dominio personalizado (ya pasó una vez y se restauró).
- **publish_onechat.py**: publica la compilación web en la rama `gh-pages` del repositorio `onechat-support/onechat`. Publica una lista fija de archivos (WEB_FILES) **más todo lo que haya bajo `build/web/assets/assets/`** (los assets propios de la app). Un error HTTP 409 «Pages already enabled» durante la publicación es inofensivo.

### 6.4 Espera y verificación en vivo (obligatoria)

- GitHub Pages tarda ~60–100 segundos en servir la versión nueva; la propagación puede ser irregular (hasta ~2–4 minutos según la ruta).
- Verificar en vivo, como mínimo:
  - Que el `main.dart.js` servido en /chat/ y en /onechat/ contiene el sello de versión nuevo (o que su MD5 coincide con el compilado local).
  - Que **cada asset nuevo o cambiado responde HTTP 200** en su URL pública. Verificar solo el MD5 de main.dart.js NO basta tras agregar assets (lección del 2026-11-24: el logo se publicó sin su imagen y la bienvenida mostró un espacio en blanco).
  - Que las páginas nuevas del sitio responden HTTP 200.
  - Que el sello de versión al final de la pestaña Perfil coincide con el publicado (es la comprobación que también hace el dueño desde su teléfono).
- **Nunca retirar un asset en la misma versión que deja de referenciarlo**: los navegadores con la compilación vieja en caché lo seguirán pidiendo y un 404 los deja rotos (pasó el 2026-11-25 con logo_onechat.jpg: la pantalla de acceso quedó sin logo hasta republicar el JPG como respaldo). Mantener el archivo viejo publicado al menos unas versiones después del renombre.
- Tras cambios de permisos/RLS en la base: probar el flujo completo de usuario nuevo (regla de la sección 4.3) además de la verificación visual.


## 7. El sitio web (getonechat.com)

Sitio estático en `~/workspace/projects/onechat/web/`, publicado por publish_site.py (sección 6). No es la app: es HTML/CSS/JS propio (`assets/site.css`, `assets/site.js`) que habla con el mismo Supabase.

### 7.1 Las páginas

- **index.html (portada):** presentación, chat directo embebido, video «Todo lo nuevo» (debajo de la lista de mejoras; se reproduce al entrar en pantalla, con sonido solo tras interacción del visitante, por regla de los navegadores), panel temporal «Early en cifras» (reloj desde el 2026-11-23 22:00 PT y conteos escritos a mano en el bloque comentado «CIFRAS DEL EARLY» del propio HTML: al cierre, 9 errores encontrados y 9 resueltos, 17 mejoras en prueba), recuadro de Centinel con el contador público de amenazas mitigadas, sección de preguntas frecuentes y pie con el contacto support@getonechat.com.
- **comunidad.html:** directorio de usuarios registrados (visible por defecto; cada perfil puede ocultarse con `show_in_directory`).
- **u.html:** página personal de cada usuario (perfil + Galería pública) según el nickname de la URL.
- **registro.html:** registro web vinculado al chat (nickname + correo + contraseña; usa su propio cliente de Supabase; confirmación por correo que aterriza en /chat/; el perfil y la reserva del nickname se completan en el primer ingreso al chat, igual que en la app).
- **cuenta.html («Mi cuenta»):** sesión solo web (sección 7.2). Marcada `noindex` y fuera del sitemap.
- **eliminar-cuenta.html:** explicación y formulario web de eliminación de cuenta (nickname + contraseña); es la URL declarada para Google Play. También `noindex`.
- **404.html:** página de error del sitio.
- **CNAME:** contiene getonechat.com (imprescindible en cada publicación del sitio).
- **robots.txt y sitemap.xml:** el sitemap incluye las páginas públicas y la extensión de video; cuenta.html y eliminar-cuenta.html quedan fuera a propósito.

### 7.2 Cómo funciona site.js

- **Sesión anónima de lectura:** al cargar, el sitio crea (o reutiliza) una sesión anónima de Supabase para poder leer los datos públicos (Comunidad, páginas personales). Esa sesión NO es una cuenta: no sirve para chatear ni cuenta como «sesión iniciada».
- **Baliza de visitas:** una vez por carga de página, site.js avisa a la función pública `log-web-visit` (fetch con keepalive, silencioso si falla) para el contador de origen (sección 9).
- **Botón de cuenta:** todas las páginas llevan en el menú un enlace a cuenta.html (`data-account-link`). Si en el navegador existe una sesión **real** (usuario no anónimo), site.js busca el nickname y el botón pasa a decir «Mi cuenta · <nickname>»; si no, dice «Iniciar sesión».
- Las páginas registro.html, cuenta.html y eliminar-cuenta.html usan **su propio cliente** de Supabase (no el de site.js) para no confundir la sesión anónima con la real.

### 7.3 «Mi cuenta» en la web (cuenta.html)

Permite usar la cuenta sin entrar al chat (pedido del dueño, en vivo desde el 2026-11-28, sin migración):

- Ingreso con nickname (vía login-with-nickname + setSession) o con correo y contraseña. Las cuentas de invitado no pueden usarla (no tienen contraseña) y la página lo explica.
- Panel: foto principal (subir/cambiar con conversión a JPEG en el navegador, máx. 1600 px, calidad 0.85; al cambiarla se intenta borrar el archivo anterior), editor de bio (máx. 160), Galería completa (subir con la misma conversión, borrar fila y archivo, elegir una foto como principal; el límite de 3 gratis lo impone el servidor) y botones «Entrar al chat» y «Cerrar sesión».
- Incluye la tarjeta «Foro — PRONTO»: el espacio reservado para el foro web (fase W3) y las funciones web futuras.

### 7.4 SEO ya hecho (no rehacer)

- Títulos y descripciones por página, canonical, Open Graph y Twitter Cards, JSON-LD de WebApplication y de FAQPage, theme-color.
- robots.txt y sitemap.xml con extensión de video; IndexNow activo y envíos aceptados.
- Search Console: propiedad de dominio verificada; portada, Comunidad y /chat/ indexadas; impresiones en resultados desde el 2026-11-27.
- Nota de criterio: el dueño pidió en su momento «palabras clave invisibles» para posicionar; se hizo la versión legítima (contenido visible y datos estructurados) porque el texto oculto lo penaliza Google. Mantener ese criterio.

## 8. Roles, moderación y seguridad de la comunidad

### 8.1 Rangos y poderes

Roles globales (campo `profiles.global_role`) y de sala (tabla `room_members`):

- **Usuario:** chatea, usa privados y susurros, favoritos, bloqueos y reportes.
- **Destacado:** distinción visual dentro de una sala por 7 días (icono de manzana junto al nickname). Sin poderes de moderación.
- **Moderador (de sala):** en las salas donde fue nombrado: silenciar, expulsar, banear y destacar. No puede nombrar moderadores ni tocar al dueño de la sala.
- **Dueño de sala:** todo lo del moderador en su sala, más nombrar y quitar a sus moderadores (desde la ficha del usuario; la persona debe haber entrado al menos una vez a esa sala). Icono de placa de sheriff, igual que el moderador.
- **Moderador global:** rol global de apoyo de moderación en toda la plataforma.
- **Staff:** modera en cualquier sala, atiende Ayuda (ve el HUD de Staff con el conteo de mensajes sin atender), nombra moderadores en las salas sin dueño (General y Ayuda), aplica Destierros temporales y ve el panel de control global y los reportes de error y de usuario. Icono de espadas cruzadas.
- **Dueño del chat (Zeeth):** máxima autoridad. Todo lo del Staff, más: Destierro permanente, ver los reportes de abuso de poder (solo él), asignar roles globales y levantar Destierros permanentes.

Asignación de roles: el dueño de sala nombra moderadores desde la ficha del usuario dentro de la sala. Los roles globales se asignan desde la propia app: Perfil → «Equipo global» (solo el dueño; RPC `set_global_role`, que no permite tocarse a sí mismo ni a otro dueño y audita en mod_actions). Todas las sanciones pasan por funciones de servidor que verifican el rol y escriben la auditoría; la app solo muestra botones.

Acciones de sala: **silenciar** (10 minutos, 1 hora o 24 horas; el servidor rechaza sus mensajes y susurros), **expulsar** (sale de la sala en el momento), **banear** (no puede volver a entrar a esa sala) y **destacar** (7 días).

### 8.2 Escalera automática por enlaces externos

En las salas, un mensaje con un enlace que no sea de YouTube **no se publica** y su autor queda silenciado automáticamente con escalera creciente: **5 minutos, 30 minutos, 2 horas, 24 horas** (guarda `link_guard()` antes de insertar en room_messages; infracciones en `link_infractions`). **No hay baneo automático**: el baneo lo decide el Staff con el historial. Los enlaces de YouTube sí se publican (como enlace con título que abre el reproductor flotante).

### 8.3 El Destierro (sanción suprema de plataforma, fase S1)

Plan completo en `docs/PLAN-SEGURIDAD-ANTITOXICOS.md`; implementación en `docs/SEGURIDAD-S1.md`. Decisión de fondo del dueño: pidió un «castigo supremo» que bloqueara por MAC; se le explicó y aceptó que **el baneo por MAC es imposible en web** (la MAC no sale de la red local). El equivalente construido:

- Al entrar, la app genera una identidad de dispositivo persistente (localStorage **y** cookie `oc_did`: borrar uno solo no basta) más una huella del navegador/equipo. Ambos viajan a log-visit, que los guarda en connection_log junto a la IP observada por el servidor.
- `apply_platform_ban(objetivo, horas, motivo)`: en una llamada bloquea **tres capas a la vez** (cuenta + dispositivo, por id y por huella + IP de la última conexión). Motivo obligatorio y auditado. Duraciones para Staff: 24 h, 7 días o 30 días. **Permanente: solo el dueño.** `lift_platform_ban` levanta capas; las permanentes solo las levanta el dueño.
- El desterrado ve la pantalla «Acceso revocado» con la fecha de término (o «permanente») y el correo de apelación, sin revelar qué capa lo detectó. Con la sesión abierta tampoco puede escribir (las políticas de inserción exigen `not account_banned()`).
- En la app: la ficha de usuario muestra a Staff/dueño la sección «Destierro (toda la plataforma)» con los destierros vigentes y el botón «Levantar».
- Límites honestos: equipo nuevo + cuenta nueva + red distinta = entra. El Destierro encarece la evasión; no la hace imposible. La puerta de entrada es fail-open ante fallos de red.
- Fases S2 (anti-evasión avanzada) y S3 (anti-doxxing) del plan NO están construidas: solo con la orden del dueño.

### 8.4 Centro de reportes y código de conducta

En vivo desde la v2026.11.25.1 (migración v1.17). Detalle en `docs/REPORTES-Y-CONDUCTA.md`.

- Un solo botón «Reportar» (barra de la sala, pestaña Perfil y ficha de usuario) con tres caminos: **error** (fallos de la app), **usuario** (conducta) y **abuso de poder** (contra quien tenga poder; la opción aparece solo si el reportado tiene poder).
- **Evidencia automática del servidor** (no capturas): al enviar, `submit_report` adjunta los últimos 30 mensajes de la sala (reporte de usuario) o las últimas 20 acciones de moderación del acusado con sus motivos (reporte de abuso), más quién reporta, cuándo, sala y versión de la app. La evidencia no se puede alterar.
- Quién ve qué: errores y reportes de usuario los ven el dueño y el Staff (los de usuario, también la moderación de esa sala). **Los reportes de abuso de poder los ve SOLO el dueño global.** Lo impone la RLS y lo re-verifica `resolve_report`.
- El centro vive en la pestaña Status (visible solo para quien tiene alcance), con filtros por estado y cierre siempre con nota registrada.
- **Código de conducta del poder:** quien tiene cualquier poder debe aceptar el código (columna conduct_accepted_at) al entrar: **7 principios** y una **escalera de 5 castigos** (llamado de atención, advertencia formal, suspensión del rol 7–30 días, retiro definitivo del rol, Destierro solo en faltas gravísimas), con **apelación ante el dueño**. Principio rector: «El que abusa del poder, pierde el poder».

### 8.5 Centinel, el bot de seguridad infantil

Nombre oficial dado por el dueño (será el corazón de su futura app de seguridad infantil). Diseño en `docs/PLAN-BOT-SEGURIDAD-INFANTIL.md`; fase B1 en vivo en `docs/SEGURIDAD-INFANTIL-B1.md`.

- **Motor de reglas en el servidor:** la función `safety_analyze()` se dispara al insertar en room_messages, direct_messages y whispers. Normaliza el texto (minúsculas, sin tildes) y lo compara con **103 patrones activos** en `safety_patterns` (expresiones regulares POSIX, 8 categorías A–H, español e inglés, editables por SQL). Hay una guarda anti-falsos-positivos para la señal de edad (por ejemplo, «tengo 16 años de experiencia» no cuenta como declaración de menor).
- **Niveles:** Nivel 1 = registro silencioso en safety_signals. Nivel 2 = aviso al Staff en Status. Nivel 3 = aviso prioritario, con **congelamiento automático solo en los casos inequívocos validados por el dueño**: señal de categoría A en cualquier contexto (congela al usuario completo) y combinación C+D en conversaciones 1:1 (congela a la pareja). Las combinaciones B+C, C+F y E+C llegan como Nivel 3 **sin** congelar (periodo de medición de 1–2 semanas antes de ampliar: eso será la fase B2).
- **Congelamientos** en safety_holds (usuario, pareja o sala), aplicados en las políticas de inserción de los tres canales. Las funciones de chequeo son security definer a propósito (ver 4.3).
- **Revisión humana:** Centinel no sanciona; el Destierro lo aplica un humano con la evidencia. RPC `safety_review(alerta, release|keep|reported, nota)`, solo Staff/dueño; `release` levanta los congelamientos de la alerta.
- **Evidencia:** la de Nivel 3 se conserva 12 meses salvo denuncia (decisión del dueño). El borrado automático a los 12 meses **aún no está construido** (no documentado como automatizado: hoy no existe ese trabajo programado).
- **Contador público:** la función `centinel_mitigated_count()` expone solo el conteo agregado de intervenciones de Nivel 3; la portada web lo muestra en el recuadro de Centinel (emblema en `web/assets/centinel.png`; emblema completo en `design/centinel_emblem.webp`).
- **Fases pendientes (solo con la orden del dueño):** B2 (ampliar el congelamiento tras la medición), B3 (aviso rojo periódico en salas) y B4 (panel «Seguridad» en Status con editor de patrones y mensaje amable de «conversación pausada»; en B1, escribir en un contexto congelado simplemente no completa el envío).

### 8.6 Otras protecciones activas

- Congelamiento de campos sensibles (v1.11): nadie puede editar su propio global_role ni sus sanciones.
- Límite anti-spam de 30 mensajes por 60 segundos (v1.20).
- Privacidad de contacto por usuario: privados y susurros se pueden cerrar (dm_open, whispers_open); **los favoritos propios siempre pueden escribir**, aunque estén cerrados. Las guardas del servidor rechazan con dm_closed / whispers_closed.
- Zumbidos desactivables por usuario (nudges_open; la guarda rechaza con nudges_closed).
- Bloqueos entre usuarios: el bloqueado no puede escribir privados ni susurros y sus mensajes se ocultan.
- Cambio de nickname atómico por RPC `change_nickname`, con enfriamiento de 7 días; los mensajes antiguos conservan el nickname original.
- Eliminación de cuenta completa (app y web), sección 5 y `docs/ELIMINACION-CUENTA.md`.

## 9. Paneles y medición

### 9.1 Los paneles (migración v1.29, RPC dashboard_*)

Todos los paneles devuelven **solo agregados: ningún panel expone IP ni correos**. El servidor verifica el rol de quien llama y responde `forbidden` a quien no tiene alcance.

- **dashboard_global()** — solo Staff y dueño global: usuarios (total, registrados, invitados, nuevos en 7 días), conexiones (hoy, 7 días, gráfico de 14 días), orígenes del chat y del sitio (7 días), páginas web más visitadas, países de las conexiones (top 8, 7 días), acciones de moderación (7 días), Destierros activos y reportes pendientes. Los días se cortan en la zona America/Los_Angeles. En la app: pestaña Status → «Panel de control».
- **dashboard_my_rooms()** — devuelve las salas que el llamante puede ver: el Staff, todas (con alcance staff); un dueño de sala, las suyas; un moderador, solo las salas donde modera.
- **dashboard_room(sala)** — para Staff, dueño de la sala y sus moderadores: mensajes de las últimas 3 horas, miembros presentes, sancionados ahora (silenciados y baneados con su hasta cuándo), historial de moderación (últimas 40 acciones con nicknames), equipo de moderación con **ranking por acciones de los últimos 7 días** (y acciones totales, conexiones 7 días, días activo y última conexión por persona) y conexiones del equipo hoy (cantidad, primera y última del día). Entrada: desde el panel de control o desde el icono de panel dentro de la propia sala.

### 9.2 Contador de origen de visitas

- Cada conexión al chat (connection_log) y cada visita al sitio (web_visits) guarda su **origen**: instagram, buscadores, facebook, whatsapp, tiktok, youtube, x, publicidad, directo, interno, otros (y «sin dato» para las conexiones anteriores a v1.29).
- **Clasificación (la misma lógica en log-visit v4 y en log-web-visit):** mandan los parámetros UTM (utm_source: instagram/ig, facebook/fb, whatsapp, tiktok, youtube/yt, twitter/x; utm_medium organic cuenta como buscadores y cpc/ppc como publicidad). Sin UTM, manda el referrer: instagram.com (incluye l.instagram.com), facebook, whatsapp, tiktok y youtube por su dominio; google, bing, duckduckgo, yahoo, ecosia, startpage y similares como buscadores; getonechat.com como interno; cualquier otro dominio como otros; sin señal, directo. La app fuera del navegador declara origen «app».
- Consejo operativo: para medir campañas con precisión, publicar los enlaces con UTM (por ejemplo, `https://getonechat.com/?utm_source=instagram`).

### 9.3 Limitaciones honestas de la medición

- ONEchat registra cada **entrada**, pero **no mide duración de sesión**: por eso los paneles muestran primera y última conexión del día y cantidad de conexiones, nunca «horas conectado».
- Los conteos de mensajes por sala son de las **últimas 3 horas** (el historial se purga por diseño).
- **Ni web_visits ni connection_log tienen purga automática todavía.** connection_log se conserva a propósito como evidencia de seguridad; web_visits necesitará un trabajo de resumen y purga cuando el volumen crezca (estimación: 1.000 visitas/día ≈ 7 MB/mes; con 10.000/día, la base gratuita de 500 MB lo notaría en ~6 meses). En web_visits quedaron 3 filas de prueba con página `/__prueba__` de la verificación de v1.29.
- La baliza pública log-web-visit podría recibir visitas falsas de terceros: el daño posible es solo cosmético (inflar estadísticas), sin acceso a datos.

## 10. Cuentas y accesos (inventario sin secretos)

Regla general: **ninguna contraseña se escribe en documentos ni se comparte por chat.** Las credenciales reutilizables viven en la bóveda segura del dueño (entradas de github.com, deepl.com, porkbun.com, zoho.com, google.com y facebook.com). La contraseña de la base de datos de Supabase la fijó solo el dueño.

- **GitHub — cuenta onechat-support:** dueña de los dos repositorios. Con ella se entra también a Supabase (SSO). Publicación mediante los scripts de la sección 6.
- **Supabase — organización ONEchat:** acceso vía GitHub (onechat-support). Panel: https://supabase.com/dashboard/project/jsdyoqmgdkqlkucebjmt
- **Porkbun — usuario onechatsupport:** dominio getonechat.com y su DNS. Autorizado gestionar el DNS; compras, renovaciones y transferencias, solo el dueño.
- **Zoho — administración con onechat.support@gmail.com:** consola mailadmin.zoho.com, organización ONEchat, plan Mail Free; superadministrador onechat@getonechat.com. Ojo: si aparece una sesión del buzón support@getonechat.com (sin permisos de administración), hay que cerrarla y entrar con la cuenta admin. La contraseña del buzón support@ la conoce solo el dueño (no está en la bóveda, por decisión suya).
- **Gmail — dos cuentas conectadas:** djserver22@gmail.com (personal del dueño; con ella se ingresa a Brevo por SSO de Google) y onechat.support@gmail.com (cuenta del proyecto: registros, «Enviar como» de support@, avisos de Search Console y de GitGuardian).
- **Brevo:** organización «ONEchat», ingreso con Google de djserver22@gmail.com.
- **Meta (Facebook e Instagram):** cuenta personal del dueño (Mario Valdes) y su Centro de cuentas, que vincula las tres cuentas de Instagram (@get.onechat, @m.valdesur, @zeeth_ptp). La contraseña de Facebook la cambió el propio dueño el 2026-11-27 y confirmó que su cuenta personal quedó asegurada.
- **DeepL:** cuenta creada con djserver22@gmail.com, sin plan activo y sin clave API (no se usa; la traducción es MyMemory).

### 10.1 Cuentas de prueba (regla «Zeth»)

Por regla del dueño, **todo nombre de prueba usa «Zeth»** (nunca «Mario» ni nombres de testadores reales):

- **ZethRegistro:** cuenta registrada de pruebas (correo zeth.registro@gmail.com). Su contraseña es conocida por los scripts de prueba del proyecto; vive en esos scripts y en la memoria de trabajo del equipo, no en esta guía.
- **PruebaZeth:** cuenta invitada persistente del equipo (uid 3d25d09a-e1b8-4462-9e89-ef3fc2b8c9b3), usada por las rondas de monitoreo del alfa (sección 11). Su sesión (solo token de refresco y uid) vive en `~/workspace/projects/onechat/.alpha/session.json` (permisos 600, fuera del control de versiones por .gitignore). Herramienta: `.alpha/alpha_tool.py` (comandos init, whoami, post, fetch y mark; el token de acceso se obtiene refrescando la sesión).
- **ZethWeb:** cuenta invitada usada en las pruebas de la web oficial.
- **Zeeth** NO es una cuenta de prueba: es la cuenta real del dueño (uid 0a2c093a-59c5-42db-bb59-5c845b6b34f2, global_role owner, correo m.valdesur@gmail.com).
- En la base quedan perfiles invitados de pruebas antiguas (ZethRepro y otros Zeth* de auditorías): su limpieza en lote queda pendiente de una futura pasada SQL con aprobación del dueño.
- Patrón de prueba por API que funciona: Python llamando a curl contra la API REST con la clave publishable (urllib tuvo problemas de lectura por el proxy). Al insertar perfiles de prueba: incluir siempre nickname_lower y pedir retorno con lista explícita de columnas (regla 4.3). Los nicknames son únicos: usar un nombre Zeth nuevo en cada batería. Un usuario puede borrar su propio perfil por REST como sí mismo (así se limpian las pruebas).

## 11. Operación recurrente

### 11.1 Rondas de monitoreo del alfa (PruebaZeth)

- Trabajo programado `onechat-alpha-rounds`: **cada hora entre las 07:00 y las 22:00** (hora del Pacífico). Con la cuenta PruebaZeth: revisa perfiles y mensajes nuevos desde la última ronda, saluda una sola vez a cada testador nuevo en General, responde en Ayuda (y preguntas dirigidas al equipo en General) solo sobre uso de la app, y reporta al dueño **solo cuando hay novedades** (testadores nuevos, preguntas respondidas, fallos o abuso).
- Lo que PruebaZeth **no** hace: no modera (no tiene poderes), no promete funciones, fechas ni precios, no discute la tecnología interna y no interviene ante abuso (lo reporta al dueño).
- Límite honesto comunicado al dueño: la presencia es por rondas (puede haber hasta ~1 hora entre respuestas), no es atención en vivo 24/7. Para avisos inmediatos de Ayuda, el dueño tiene el HUD de Staff en su propia cuenta Zeeth.
- Testadores conocidos al cierre: YouShookMe (el primero; su perfil actual es un invitado creado el 2026-11-27), piconeta, mark, Zeta, colinski, Roa, koala, xinnittha, Mkrena (registrada; se ofreció como moderadora gratuita de enero a junio: decisión del dueño pendiente) y leandrosckhy1. La ficha de cada uno vive en `~/memory/people/` del asistente y el grupo en `~/memory/groups/onechat-alpha-testers.md`.

### 11.2 Trabajos automáticos del sistema

- **Purga de mensajes cada 3 horas** (pg_cron, sección 4.4).
- **Limpieza de privados al cerrar sesión e ingresar** (sección 4.4).
- El panel «Early en cifras» de la portada NO es automático en sus conteos: se actualizan a mano en el HTML cuando el dueño lo pide.

### 11.3 Revisiones programadas y casos abiertos al cierre

- **Casos de Meta por el hackeo de 2024 (revisión programada: 1 de diciembre de 2026, ~10:00 PT, trabajo `meta-casos-revision-2026-12-01`, solo lectura):** contexto breve: el 19-03-2024 un intruso tomó la cuenta de Facebook del dueño, le quitó la fanpage ZeethGames y corrió anuncios maliciosos. El 2026-11-27 se presentaron las tres gestiones, reunidas en **1 caso abierto «Activo hackeado» (recibido el 27 nov 2026, sin número visible ni resolución)**: apelación de la cuenta publicitaria 36845004 (inhabilitada por «actividad inusual»; la revisión automática no la restauró; saldo pendiente US$3,88 + US$0,47 de impuestos del cargo fallido del 2024; **sin método de pago registrado**), recuperación de ZeethGames (página ID 940657572659306, en un Business Manager «Page Video» sin acceso) y reclamo de US$43,88 de cargos no autorizados (US$40 cobrados el 26-03-2024 en cinco cargos de US$8 + los US$3,88 fallidos). La revisión del 1 de diciembre solo comprueba el estado y reporta: **no** presenta nada nuevo, **no** agrega método de pago, **no** paga y **no** inicia la revisión de seguridad (ese paso, que pide al dueño verificar un método de pago y confirmar su identidad, es decisión personal suya y sigue pendiente). Textos y evidencia: `~/workspace/your_files/apelaciones-meta/`.
- **DKIM de Zoho:** verificado el 2026-11-29 (sección 2.3). Tema cerrado; la verificación programada para el 2026-11-28 ya cumplió su ciclo.

### 11.4 Respaldos: qué hay y qué falta

- **Código:** repositorio local con historial Git completo + respaldo remoto en GitHub (rama principal del repo `onechat`) y las compilaciones publicadas en gh-pages y en el repo del sitio. El directorio de trabajo completo vive en `~/workspace/projects/onechat/`.
- **Documentación:** la carpeta `docs/` (sección 15) es parte del repositorio.
- **Base de datos:** en el plan Free de Supabase no hay respaldos automáticos configurados por el proyecto más allá de la operación de la propia plataforma; **no existe hoy una exportación periódica de la base** (brecha conocida: si el proyecto crece, contratar el plan Pro o programar exportaciones). Las migraciones en `supabase/` permiten reconstruir el esquema completo desde cero aplicando v0 a v1.29 en orden.
- **No automatizado (requiere humano o asistente):** publicar versiones, aplicar migraciones y desplegar Edge Functions (se hacen desde el panel de Supabase), responder reportes, moderar, y cualquier decisión de la sección 13.


## 12. Procedimientos de incidente

### 12.1 Spam o cuenta comprometida inundando las salas

- Primero contener: un moderador de la sala puede silenciar (10 min / 1 h / 24 h); el Staff puede actuar en cualquier sala.
- Si es volumen automatizado, el límite de 30 mensajes por 60 segundos ya corta el flood; la cuenta seguirá limitada aunque cambie de sala.
- Si la conducta es de plataforma (varias salas, evasión), aplicar el **Destierro** desde la ficha del usuario (Staff: temporal; dueño: también permanente), con motivo claro: queda auditado y bloquea cuenta, dispositivo e IP a la vez.
- Revisar después el centro de reportes y el historial de moderación de las salas afectadas; si Centinel generó alertas, revisarlas con `safety_review` (no liberar congelamientos sin leer la evidencia).

### 12.2 Usuario tóxico reincidente

- Seguir la escalera: sanciones de sala (silencio, expulsión, baneo de sala) con su registro en mod_actions; la evidencia queda sola.
- Reincidencia entre salas o evasión con cuentas nuevas en el mismo dispositivo: Destierro (el dispositivo y la IP de la última conexión ya están en connection_log, visible en la ficha para Staff/dueño).
- Si el acusado es alguien con poder, el camino es el reporte de **abuso de poder** (solo lo ve el dueño) y la escalera del código de conducta (sección 8.4).
- Límites honestos: un evasor con equipo, cuenta y red nuevos volverá a entrar; el sistema encarece la vuelta, no la impide. Las fases S2/S3 que endurecen esto están pendientes de la orden del dueño.

### 12.3 Error tras publicar una versión («el arreglo no se ve»)

- Causa n.º 1 histórica: **caché del navegador** ejecutando la compilación anterior. Antes de tocar código: cerrar la pestaña, reabrir la dirección completa y comprobar el **sello de versión al final de la pestaña Perfil**. Si el sello es el viejo, es caché, no un fallo del arreglo (al dueño le pasó en su navegador integrado; escribir la dirección completa en Safari lo resolvió).
- Comprobar en vivo: que main.dart.js servido trae el sello nuevo y que los assets nuevos responden HTTP 200 (sección 6.4). Si un asset da 404, republicarlo de inmediato como respaldo aunque la versión nueva ya no lo referencie.
- Si el fallo es de permisos tras una migración (error 42501 o perfiles que no cargan): sospechar la regla 4.3 (retorno completo sobre profiles) y probar el flujo de usuario nuevo completo.
- Si el fallo es de acceso por nickname: revisar CORS de la Edge Function afectada simulando un navegador (preflight OPTIONS).

### 12.4 Caída de Supabase o de GitHub Pages

- ONEchat es un sitio estático + API: si GitHub Pages cae, no hay nada que migrar en caliente; se espera la recuperación del servicio (páginas de estado de GitHub y de Supabase) y se comunica por los canales del dueño (Instagram @get.onechat) si la caída se prolonga. La base de datos no se pierde por una caída de Pages, ni la web por una caída de Supabase (aunque sin API no hay chat en vivo).
- Si Supabase degrada el plan Free (lentitud de 0,4–1,2 s por consulta es lo normal en Free), la mitigación prevista es el plan Pro (US$25/mes), siempre con aprobación del dueño.

### 12.5 Cómo revertir una publicación

- **App/sitio:** volver al commit anterior del código en el repositorio local, restaurar el sello de versión que corresponda en config.dart, recompilar ambas rutas y repetir la publicación completa (sección 6). GitHub Pages sirve lo último publicado: no hay «rollback» de un clic, se revierte republicando.
- **Migración de base de datos:** no existen migraciones de bajada (down) en el proyecto. Una migración mala se corrige **hacia adelante** con una migración nueva (la siguiente libre es v1.30) que deshaga o compense el cambio, nunca editando la migración ya aplicada.
- **Edge Function:** redesplegar la versión anterior de su `index.ts` desde el historial Git local.

## 13. Estado y pendientes (decisiones del dueño: no tocar sin su orden)

Todo lo de esta sección está **congelado a propósito**. Quien opere la plataforma no lo construye, no lo publica y no lo decide sin la orden expresa de Mario:

- **Documento legal** (Términos de Uso, Normas, Seguridad Infantil y Privacidad): borrador v0.1 en `docs/TERMINOS-Y-NORMAS-BORRADOR.md`, **NO publicado** por orden expresa del dueño. Pendiente que él elija la **ley aplicable** (recomendación entregada: Nevada como rectora + cláusula que respeta los derechos irrenunciables de los usuarios de Chile; sin respuesta) y quién es el responsable legal (persona natural o la empresa, según la decisión de la SpA). De eso depende publicar las páginas legales, requisito para Google Play.
- **Empresa en Chile (SpA):** guía entregada (`docs/GUIA-SPA-DESDE-EEUU.md`). El dueño evalúa que su hermana en Chile cree la empresa y haga los trámites (su ClaveÚnica está bloqueada y no puede viajar al consulado). Estructura **sin decidir** entre: (a) ella como apoderada con poder apostillado y la SpA a nombre de Mario, (b) ella la crea a su nombre y transfiere las acciones después (con promesa de cesión notarial firmada ahora), o (c) empresa 100% de ella. Su respuesta («lo pienso y te confirmo», 2026-11-26) sigue pendiente. Esta decisión arrastra el tipo de cuenta de Play Console y el responsable del documento legal.
- **Google Play:** plan completo entregado (`docs/PLAN-PLAY-STORE.md`, PDF en la meta del proyecto). Datos duros: desde el 2026-08-31 las apps nuevas deben apuntar a API 36; las cuentas personales creadas después del 2023-11-13 exigen prueba cerrada con 12 o más testadores por 14 días continuos + cuestionario; las cuentas de organización están exentas de esa prueba pero necesitan número DUNS (gratuito, lento). Costo de la cuenta: US$25 una sola vez. Estrategia por país **aprobada**: una sola app con fichas por país (Chile, México, Argentina, Colombia, Perú, España) y páginas web por país; la sala del país se abre sola por IP. Ya está hecho y declarado listo: la eliminación de cuenta (URL web incluida). Falta: crear la cuenta de Play Console (arrastrada por la decisión de la SpA), publicar el documento legal, formulario de seguridad de datos, clasificación IARC y contacto de seguridad infantil. También se sugirió una búsqueda formal de marca para el nombre ONEchat antes del lanzamiento fuerte (el nombre está ocupado por terceros en otros países); no ha sido ordenada.
- **Foro web (fase W3):** no construido. La tarjeta «Foro — PRONTO» de cuenta.html es solo el marcador de posición.
- **Vitrina Premium (fase W4):** no construida (el dominio propio de esa fase ya se resolvió: getonechat.com).
- **Premium y resto de la Etapa 6:** Cine juntos ya existe (con puerta Premium o Staff/dueño), pero el sistema Premium (cobros, planes) no está construido. Juegos restantes con el mismo patrón del Gato: Conecta 4, Damas, Ludo y Ajedrez (las tablas ya lo soportan). No construir sin orden.
- **Antitóxicos S2 y S3:** planes aprobados en papel (`docs/PLAN-SEGURIDAD-ANTITOXICOS.md`), no construidos.
- **Centinel B2, B3 y B4:** no construidas (sección 8.5). Tampoco el borrado automático de evidencia a los 12 meses.
- **Temas nostálgicos restantes:** solo «Mensajero 2000» está hecho; los otros nueve esperan su orden, uno por uno.
- **«Ver juntos» (modo compañero para streaming):** evaluado el 2026-11-26: ver Netflix u otros dentro de ONEchat **no es viable** (bloqueo de incrustación, DRM, sin API de control; pedir credenciales de terceros es un patrón que Google Play rechaza). La alternativa viable propuesta (enlace que cada uno abre en su app, cuenta regresiva sincronizada 3-2-1, temporizador compartido y botón de resincronizar) espera la decisión del dueño. No construir la versión con credenciales en ninguna circunstancia. Detalle en `docs/CINE-STREAMING-VIABILIDAD.md`.
- **Regalos físicos Premium:** idea del dueño con viabilidad verificada (operadores internacionales de floristas locales; modelo recomendado: reventa con Stripe, que requiere la empresa). Solo imaginado y evaluado: **no construir** sin su orden. Detalle en `docs/REGALOS-FISICOS-VIABILIDAD.md`.
- **Ampliar el catálogo de Cine juntos:** las 15 películas actuales fueron verificadas una por una (legales e incrustables). Crecerlo requiere la misma verificación título a título.
- **App de seguridad infantil para padres** (proyecto nuevo, corazón: Centinel): el dueño decidió avanzar **solo creativamente** (ideas y concepto) mientras la prioridad es terminar ONEchat y dejarlo en beta abierta. Análisis de mercado y arquitectura entregado el 2026-11-25. Sin construir.
- **CONY BIKER** (serie animada infantil, proyecto aparte): en pausa por instrucción expresa del dueño desde el 2026-11-23. No tocar hasta que él lo reactive.
- **Servidor Shaiya** (proyecto aparte): plan y cotización entregados (recomendado ReliableSite Miami US$169/mes; económico InterServer Dallas US$80/mes). Ningún servidor contratado. Si se inicia: el montaje debe incluir automatización local (arranque automático, vigilante, respaldos con copia externa y alertas) y manual de administración completo, para que no dependa del asistente.
- **Menores pendientes del dueño:** borrar la clave SMTP sobrante de Brevo; decidir sobre la oferta de moderación de Mkrena (enero a junio); fijar categoría y correo de contacto en Instagram; responder si marca como falso positivo la alerta de GitGuardian; decidir el paso de verificación de identidad y método de pago de la revisión de seguridad de Meta (caso de la sección 11.3).

## 14. Glosario y convenciones de nombres

- **Galería:** el nombre oficial de la función de fotos del perfil y de la web. Nunca «fotolog» (término eliminado por decisión del dueño; solo aparece como nombre evocativo en la lista futura de temas).
- **Centinel:** el bot de seguridad infantil de ONEchat (nombre dado por el dueño). Sin tilde y con C.
- **Destierro:** la sanción suprema de plataforma (cuenta + dispositivo + IP). Se escribe con mayúscula cuando nombra la función.
- **Mensajero 2000:** el tema visual nostálgico (homenaje evocativo al mensajero clásico). Los temas futuros también usan nombres evocativos, jamás marcas registradas.
- **Zeeth:** la cuenta y el nombre del dueño dentro de ONEchat. **Zeth:** la raíz obligatoria de todos los nombres de prueba (PruebaZeth, ZethRegistro, ZethWeb). No confundirlos: Zeeth es real; Zeth es prueba.
- **Early / acceso anticipado:** el estado actual del proyecto. La píldora «Early Access • Fase Alfa» acompaña al logo oficial mientras dure.
- **Cine juntos:** ver YouTube sincronizado 1:1 en un privado. **Ver juntos:** el modo compañero propuesto para plataformas de streaming (no construido).
- **Zumbido:** el aviso estilo mensajero clásico en los privados (kind 'nudge'); el sonido de la app es sintetizado, no el audio original protegido.
- **Panel de control:** los dashboards de la sección 9 (global y por sala), dentro de la app.
- **Mi cuenta:** la página web cuenta.html para usar la cuenta sin entrar al chat.
- **Sala General:** la sala sin dueño que es la primera pestaña; no confundir con «Plataforma» (la sección de Ayuda).
- **HUD de Staff:** el icono de soporte con el conteo de mensajes sin atender en Ayuda, visible solo para Staff y dueño.

## 15. Índice de documentos del proyecto

Todo vive en `~/workspace/projects/onechat/docs/`. Una línea por documento:

- **GUIA-CONTINUIDAD-2026-11-29.md:** esta guía (punto de control completo del proyecto).
- **MANUAL-ADMINISTRACION.md:** manual operativo v1.0 (2026-11-24): cuentas, roles, moderación diaria, publicación y solución de problemas de la época; parcialmente superado por esta guía.
- **ARQUITECTURA.md:** arquitectura técnica original del proyecto.
- **ONEchat-documento-maestro-v1.md** (en la raíz del proyecto, no en docs/): el Documento Maestro v1.0 del dueño: visión y requisitos fundacionales vigentes.
- **ETAPA-0.md a ETAPA-5.md:** el detalle de construcción de cada etapa (fundación, MVP, social, moderación, temas, traducción).
- **SALAS.md:** diseño y listado de las salas v2.
- **AYUDA-STAFF.md:** la sala Ayuda y el HUD de Staff.
- **JUEGOS-GATO.md:** el juego del Gato 1 contra 1 en privados.
- **ARREGLOS-ALFA.md:** la ronda de correcciones de fallos del alfa (2026-11-24).
- **ESTADO-EARLY-Y-AGENDA.md:** estado del acceso anticipado: lo solucionado y lo agendado (foto al 2026-11-24).
- **CAMBIOS-POST-ALFA.md:** la lista de las 17 mejoras Beta y su especificación (integradas al Early el 2026-11-26 por orden del dueño).
- **INTEGRACION-BETA.md:** cómo se construyeron y verificaron los lotes de la integración Beta (migraciones v1.22 a v1.24).
- **PESTANAS-LIMPIEZA-Y-GALERIA.md:** salas abiertas con pestañas, purga de mensajes de 3 h, arreglo de la Galería y reproductor flotante (v1.25 y app .4–.6).
- **PRIVADOS-Y-RECORDS.md:** privados efímeros al cerrar sesión y récord de juegos por pareja (v1.26).
- **ZUMBIDO-Y-TEMAS.md:** zumbidos estilo mensajero, su interruptor y los temas nostálgicos (v1.27 y v1.28).
- **CATALOGO-CINE.md:** criterio y listado de las 15 películas gratuitas y legales de Cine juntos.
- **CINE-STREAMING-VIABILIDAD.md:** por qué el streaming comercial no se puede integrar y la alternativa «Ver juntos».
- **PLAN-WEB-OFICIAL.md:** el plan de la web oficial (fases W1 a W4, diseño mezcla A + C).
- **WEB-OFICIAL-W1-W2.md:** la construcción en vivo de la portada, Comunidad y Galería web.
- **CUENTA-WEB.md:** «Mi cuenta» en la web: sesión sin chat, bio y Galería (2026-11-28).
- **PANELES-Y-ORIGEN.md:** paneles de control, dashboards por rol y contador de origen de visitas (v1.29).
- **PLAN-SEGURIDAD-ANTITOXICOS.md:** el plan antitóxicos completo (S1, S2 y S3) aprobado por el dueño.
- **SEGURIDAD-S1.md:** la fase S1 construida: el Destierro, con su verificación de 12 controles.
- **PLAN-REPORTES-Y-CONDUCTA.md:** el plan del centro de reportes y el código de conducta.
- **REPORTES-Y-CONDUCTA.md:** la implementación en vivo del centro de reportes y la conducta (v1.17).
- **PLAN-BOT-SEGURIDAD-INFANTIL.md:** el diseño de Centinel (categorías, niveles, fases B1 a B4 y decisiones del dueño).
- **SEGURIDAD-INFANTIL-B1.md:** la fase B1 de Centinel en vivo: motor de 103 patrones, congelamientos y verificación.
- **AUDITORIA-SEGURIDAD.md:** la auditoría defensiva del 2026-11-25 (33 controles) y sus correcciones (v1.20).
- **ELIMINACION-CUENTA.md:** la eliminación de cuenta en app y web para Google Play (v1.21).
- **TERMINOS-Y-NORMAS-BORRADOR.md:** borrador v0.1 de Términos, Normas, Seguridad Infantil y Privacidad. NO publicar sin autorización del dueño.
- **PLAN-PLAY-STORE.md:** el plan completo de publicación en Google Play (cuenta, requisitos, estrategia por país, costos y tiempos).
- **GUIA-SPA-DESDE-EEUU.md:** la guía para constituir la SpA en Chile desde Estados Unidos y las tres estructuras posibles con su hermana.
- **REGALOS-FISICOS-VIABILIDAD.md:** la evaluación de viabilidad de los regalos físicos Premium (no construir sin orden).
- **INFORME-ORTOGRAFIA-Y-RASTREO.md:** la revisión ortográfica completa y el rastreo del invitado «Mario» del 2026-11-24.

---

*Guía de continuidad generada el 29 de noviembre de 2026, con la plataforma en la versión v2026.11.28.1 y la base de datos en la migración v1.29. Es una foto del proyecto a esta fecha: si el sistema en vivo difiere de esta guía, manda el sistema en vivo y la guía debe actualizarse. La regla de oro no cambia: el dueño aprueba gastos, publicaciones y cambios de alcance.*
