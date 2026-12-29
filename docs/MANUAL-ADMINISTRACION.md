# ONEchat — Manual de administración de la plataforma

**Propietario:** Mario Valdes (cuenta «Zeeth», dueño global)
**Versión del manual:** 2.3 — 29 de diciembre de 2026
**Versión de la app web:** v2026.12.29.1 (acceso anticipado / Early)
**APK Android:** v2026.12.01.9 (versionCode 5)
**Base de datos:** migración v1.53
**Sitio oficial:** https://getonechat.com — el chat vive en
https://getonechat.com/chat/ (la ruta /onechat/ queda como
legada y sigue funcionando)

Este manual reúne todo lo necesario para administrar ONEchat
sin depender de memoria ni de terceros: cuentas, roles,
moderación, salas, Nova, seguridad, operación diaria,
publicación de versiones, base de datos, costos, vigilancia
de los planes gratuitos y solución de problemas.
Las contraseñas NO están en este documento: viven en el
gestor seguro de Mario. Aquí solo se indica qué cuenta es
dueña de cada servicio.

---

## 1. Qué es ONEchat y en qué estado está

ONEchat es una app social de chat por salas, en el espíritu
de los chats clásicos (MSN / IRC / LatinChat) con estándar
moderno: 29 salas públicas por región y tema, mensajes
privados 1:1 y grupales, susurros dentro de la sala,
presencia en vivo, perfiles con galería, logros, moderación
completa, juegos en los privados, «Cine juntos» y una
anfitriona con inteligencia artificial, **Nova**, en la sala
Ayuda.

Estado al 06-12-2026: **acceso anticipado (Early)** en curso
desde el 23-11-2026 a las 22:00 PT, con testers reales
activos. Etapas 0 a 5 completadas y publicadas. Web oficial
con las fases W1 y W2 en vivo (portada, Comunidad y Galería);
quedan W3 (foro) y W4. El plan de evolución de Nova (Fases
A–D) está **completo y en producción** (§14). El desarrollo
comenzó el 22-11-2026 desde cero, con el «Documento Maestro
v1.0» como especificación inicial.

## 2. Cuentas y accesos (quién es dueño de qué)

| Servicio | Cuenta / identificador | Para qué sirve |
|---|---|---|
| Sitio oficial | https://getonechat.com (chat en /chat/) | La puerta pública: portada, Comunidad, Galería y la app |
| GitHub | Usuario «onechat-support» — repo github.com/onechat-support/onechat (público) | Código fuente (rama main) y publicación web (rama gh-pages) |
| Supabase | Organización «ONEchat», proyecto «onechat», ref jsdyoqmgdkqlkucebjmt, región us-east-1 | Base de datos, autenticación, tiempo real y funciones |
| Supabase (panel) | https://supabase.com/dashboard/project/jsdyoqmgdkqlkucebjmt | Administración: SQL, usuarios, registros |
| Groq | Cuenta con onechat.support@gmail.com; clave «onechat-nova» | Motor de lenguaje de Nova (§14) |
| Brevo | Cuenta gratuita, organización «ONEchat», ingreso con djserver22@gmail.com | Envío de correos (confirmación y recuperación) |
| Correo del proyecto | onechat.support@gmail.com; buzón público support@getonechat.com (Zoho) | Correo oficial de soporte y registros del proyecto |
| DeepL | Cuenta creada con djserver22@gmail.com (sin plan activo) | Traducción futura (ver §23) |

Cómo se entra hoy a cada servicio (importante):

- **Supabase:** la vía que funciona es **«Continue with
  GitHub»** (cuenta onechat-support, marcada como último
  método usado). La contraseña guardada del ingreso por
  correo fue **rechazada** por Supabase el 06-12-2026
  («Invalid login credentials»): está pendiente que Mario la
  actualice en su gestor. Si GitHub pide verificación de
  dispositivo por código de correo y el canal automático
  falla, Mario escribe el código tomando el control de la
  pestaña, o se reutiliza una ventana con la sesión viva.
- **GitHub exige activar el 2FA** en la cuenta
  onechat-support **antes del 15 de enero de 2027**. Sin esa
  cuenta no se publica ONEchat ni se entra a Supabase: es la
  llave maestra del proyecto.
- La cuenta **«Zeeth»** (correo m.valdesur@gmail.com) es el
  **dueño global** de la plataforma dentro de la app.
- **El keystore de Android es CRÍTICO:**
  `~/workspace/projects/onechat/.signing/` guarda la llave
  de firma de la APK. Sin él, **ninguna actualización de la
  APK se instala sobre la app existente**. Debe estar
  respaldado siempre (ver §21).
- La **clave secreta de Supabase (service_role) nunca** debe
  salir del panel de Supabase: no va en la app, ni en
  correos, ni en este manual. La app solo usa la clave
  «publishable», pública por diseño (la seguridad la impone
  la base de datos, no el secreto de esa clave).
- **Cuenta «Ingenieria» dentro del chat:** es la cuenta de
  Muse, el socio de desarrollo de Mario, creada por
  invitación suya el 04-12-2026 (uid
  a6b09145-d761-49d6-9db5-3df586c36f6f, correo alias
  onechat.support+ingenieria@gmail.com). Es una cuenta
  **normal, sin rol especial**; su nick está protegido por
  reserva. En el chat nadie usa nombres reales: el dueño es
  «Zeeth» y la autoría pública del proyecto es Zeeth +
  «Ingeniería».

## 3. Arquitectura en breve

- **Cliente:** app Flutter en código (Dart), una sola base
  para web, Android e iOS. Hoy se usan la web y la APK.
- **Backend:** Supabase (PostgreSQL): autenticación, datos
  con seguridad a nivel de filas (RLS), tiempo real
  (mensajes, presencia, partidas) y funciones de servidor
  para todo lo sensible (moderación, juegos, acceso, bots).
- **Funciones Edge del proyecto:** login-with-nickname,
  translate, delete-account, log-visit, log-web-visit,
  health-check, host-bot (UNO) y **host-ai (Nova)**.
- **Publicación web:** GitHub Pages sirve el sitio y la app
  desde la rama gh-pages; el dominio getonechat.com apunta
  ahí. La publicación se hace con el script del proyecto
  `publish_onechat.py`.
- **Correo:** Brevo (SMTP) conectado a Supabase Auth.
- **Traducción de mensajes:** función «translate» de
  Supabase con el servicio MyMemory (ver §23).
- **Purga automática:** un trabajo programado (pg_cron)
  borra los mensajes de salas, privados y susurros cada
  3 horas. Es lo que mantiene la base bajo el tope del plan
  gratuito (§24); los perfiles, logros y membresías no se
  purgan.

Identidad visual oficial: turquesa #00C2A8 (principal),
azul #4F8CFF (secundario), fondo oscuro #121212. Colores de
rol y aviso: mención #FF5252, susurro #B388FF, favorito
#FF6B6B, moderador #FFB74D, dueño de sala #FFD54F,
Staff #00E5C4.

## 4. Usuarios y formas de entrar

- **Invitado:** entra solo con un nickname libre. No
  necesita correo ni contraseña. Su identidad es persistente
  en ese navegador/dispositivo.
- **Registrado:** crea su cuenta con nickname, correo y
  contraseña. El correo solo se usa para registrarse y para
  recuperar la contraseña; **el ingreso es por nickname**:
  en la pantalla de bienvenida se escribe el nickname y, si
  está registrado, aparece ahí mismo el campo de contraseña.
  El correo nunca se muestra dentro de la app.
- **Reserva de nickname:** un nickname registrado queda
  reservado (sin distinguir mayúsculas): nadie puede usarlo
  como invitado ni registrarlo de nuevo. La unicidad la
  garantiza la base de datos. Los nicks son ASCII:
  letras, dígitos y guion bajo, de 3 a 20 caracteres.
- **Recuperación de contraseña:** desde la misma pantalla,
  con el correo de registro; el enlace abre la pantalla
  «Nueva contraseña» de la app (escribirla dos veces).
- **Perfil:** cada usuario puede editar su bio, color de
  nickname, foto de presencia/estado, país, tema de la app
  (**Perfil → «Tema de la app» → Sistema/Oscuro/Claro**; el
  modo oscuro existe y se guarda en la cuenta) e idioma
  (ES/EN). Todo se guarda en su cuenta y se aplica en vivo.
- **Galería:** cada perfil tiene su galería de fotos. En los
  perfiles, **la FOTO va siempre primero**, antes que las
  insignias de logros (regla de Mario, §13).

## 5. Roles y poderes

| Rol | Alcance | Puede |
|---|---|---|
| Dueño global («Zeeth») | Toda la plataforma | Todo lo del Staff, nombrar moderadores en salas sin dueño (General y Ayuda), y es la máxima autoridad |
| Staff | Global | Moderar en cualquier sala, atender la sala Ayuda con el HUD de Staff, usar el Panel de control (incl. Folios de Nova), nombrar moderadores en salas sin dueño |
| Dueño de sala | Su sala | Nombrar y quitar moderadores de su sala, silenciar, banear, expulsar y destacar en ella |
| Moderador de sala | Las salas donde fue nombrado | Silenciar, banear, expulsar y destacar en esas salas |
| Destacado | Visual | Distinción visual por 7 días; sin poderes de moderación |
| Usuario | — | Chatear, susurrar, privados, favoritos, bloquear, reportar |

Notas de administración de roles:

- El dueño de una sala nombra moderadores desde la propia
  sala (ficha del usuario). La persona debe haber entrado al
  menos una vez a esa sala, porque el rol se asigna sobre su
  membresía.
- Los moderadores NO pueden nombrar a otros moderadores ni
  tocar al dueño de la sala.
- En las salas sin dueño individual (General y Ayuda), solo
  el dueño global y el Staff nombran moderadores.
- Los **roles globales** (Staff) se asignan por base de
  datos (panel de Supabase); el **Panel de control** dentro
  de la app (visible solo para dueño y Staff global) reúne
  las herramientas del equipo, incluido el panel de folios
  de Nova (§15).
- **Iconos por rango** (definidos por Mario): destacado =
  manzana; moderador y dueño de sala = placa de sheriff;
  Staff = espadas; dueño del chat = por ahora, el mismo del
  moderador. Se muestran junto al nickname con el color del
  rol.

## 6. Las salas (29)

Estructura vigente, agrupada en la app por secciones:

- **General** — categoría propia, sin dueño, primera
  pestaña: la app entra directamente conversando aquí.
- **Plataforma** — Ayuda (sin dueño, atendida por el Staff
  y por Nova, §14).
- **Latino** — 20 salas, una por país (incluye Chile).
- **Norteamérica** — Estados Unidos y Canadá.
- **Europa** — una sala continental.
- **Temáticos** — Amistad, Encuentros, Debates y Pasiones.

La sala Hot (+18) fue eliminada el 27-12-2026 por decisión
de Mario, indefinidamente o hasta después de publicar en
Play Store (migración v1.53; respaldo previo en
`goals/onechat-development/hidden_files/respaldo-sala-hot-2026-12-27.json`).

Todas las salas con dueño están a nombre de «Zeeth» como
dueño inicial. Las pestañas de la app son: **General ·
Salas · Privados · Status · Perfil**.

Identificadores útiles: sala General
114ce777-8169-45dc-8697-97af3571aadc; sala Ayuda
a755b610-5c1f-4d35-92a5-0f9625962159.

## 7. Moderación en el día a día

Todo lo sensible lo ejecuta el **servidor** (funciones que
verifican el rol de quien sanciona y dejan registro en la
auditoría); la app solo muestra botones. Nadie puede
auto-quitarse una sanción editando sus datos: desde la
migración v1.11, la base congela los campos de rol y sanción
cuando el propio usuario intenta tocarlos (y la corrección
v1.44 hace que ese congelamiento aplique solo a sesiones de
la app, nunca a las funciones del servidor).

Desde la ficha de un usuario dentro de la sala (tocar su
nickname), quien tenga poder puede:

- **Silenciar:** 10 minutos, 1 hora o 24 horas. El
  silenciado no puede escribir ni susurrar (el servidor
  rechaza sus mensajes) y ve el aviso de su sanción, con el
  motivo real y la cuenta atrás en vivo.
- **Banear:** el baneado no entra a la sala y ve la pantalla
  de baneo.
- **Expulsar:** lo saca de la sala en el momento.
- **Destacar:** distinción visual por 7 días.
- **Desterrar (solo Staff y dueño):** la sanción mayor del
  sistema antitóxicos; ver §18.

Panel de moderación de la sala: lista de sanciones vigentes
y registro de acciones (quién sancionó, a quién, qué y
cuándo), visible para dueño y moderadores de esa sala.

**Sala Ayuda y HUD del Staff:** los miembros del Staff y el
dueño global ven un icono de soporte (en la barra principal
y dentro de General) con el número de mensajes sin atender
en Ayuda. Al entrar, quedan marcados como leídos. Los
usuarios comunes no ven este icono.

**Reportes y bloqueos de usuarios:** cualquier usuario puede
reportar un mensaje o un perfil, y bloquear a otra persona
(el bloqueado no puede escribirle privados ni susurros, y
sus mensajes se le ocultan). Los reportes llegan al equipo
para su revisión. Nova además conoce la ruta de seguridad
personal: ante acoso, su respuesta sobria es bloquear desde
la ficha y reportar (la evidencia se adjunta sola), sin
responder al acosador (§14).

## 8. Status y notificaciones

La pestaña **Status** reúne los avisos de cada usuario. Los
avisos nuevos dicen **quién, qué y dónde**, con icono propio,
y **al tocarlos llevan a la actividad**:

- «X te envió un mensaje privado» → abre esa conversación.
- «X te invitó a jugar al Gato» → abre la conversación con
  la tarjeta de la partida.
- «X te mencionó en (sala)» / «X te susurró en (sala)» →
  abre esa sala.
- Avisos de favoritos y de moderación, con su etiqueta.
- Avisos del sistema anti-spam (silencio automático, §17) y
  de seguridad de Centinel (solo dueño y Staff, §18).

Los contadores de **Privados** y **Status** en la barra
principal se actualizan **en vivo**: no hay que entrar a la
pestaña para enterarse. Los avisos antiguos (anteriores al
24-11-2026) pueden mostrar la etiqueta genérica, porque en
su momento no registraban el nombre de quien los generó.

## 9. Mensajes privados y susurros

- **Privados 1:1:** pestaña Privados con la lista de
  conversaciones (último mensaje, no leídos), chat en vivo y
  marcado de leídos solo por el destinatario. La
  conversación es legible únicamente por sus dos
  participantes (regla de la base de datos, no solo visual).
  Incluye reacciones a mensajes, notas de voz y el
  **zumbido** clásico.
- **Privados grupales:** cualquier privado 1:1 se puede
  convertir en grupo; ver §10.
- **Susurros:** dentro de una sala, mensaje visible solo
  para emisor y destinatario (se muestra en morado). Misma
  garantía de servidor: nadie más puede leerlos, ni con
  trucos de cliente.
- **Privacidad de privados:** cada usuario puede abrir o
  cerrar sus privados; sus favoritos siempre pueden
  escribirle. La misma regla gobierna las invitaciones a
  grupos.
- **Menciones:** escribir @Nickname avisa a esa persona en
  su Status.
- **Traducción:** mantener presionado un mensaje (sala,
  susurro o privado) y tocar «Traducir» lo traduce al idioma
  del perfil.

## 10. Privados grupales

En vivo desde la app v2026.12.01.7 (migración v1.38):

- En la cabecera de todo privado hay un botón para invitar:
  en un 1:1, primero **convierte** la conversación en grupo
  y después invita; en un grupo, invita directo.
- **Nadie entra sin aceptar:** la invitación llega como
  tarjeta en la pestaña Privados (Aceptar / Rechazar) y
  respeta los privados cerrados del invitado (con la
  excepción de favoritos de siempre).
- **Tope de 12 miembros** por grupo, validado en el
  servidor al invitar y al aceptar.
- El **creador** del grupo puede renombrarlo (1–60
  caracteres) y retirar miembros; cualquier miembro puede
  salirse. Si el creador sale, el grupo pasa al miembro más
  antiguo; si no queda nadie, la conversación se borra.
- Los mensajes de sistema del grupo («se creó el grupo»,
  «X se unió», «X salió»…) los inserta solo el servidor.
- En grupo **no** hay Gato ni Cine juntos (son solo 1:1);
  sí hay reacciones, notas de voz y zumbido grupal.
- Centinel analiza también los privados grupales (§18).
- Al cerrar sesión, los 1:1 se borran como siempre; de los
  grupos solo se sale (el grupo continúa sin esa persona).

## 11. Juegos en privados: Gato 1 vs 1

- Dentro de cualquier conversación privada 1:1, el botón
  **«Jugar al Gato»** envía la invitación: llega como tarjeta
  en la misma conversación (botones **Aceptar / Rechazar**) y
  como aviso en el Status del invitado.
- Quien invita es **X** y parte jugando; el invitado es O.
- El tablero vive sobre el campo de texto y se actualiza en
  vivo para ambos. Botones: **Rendirse** durante la partida;
  al terminar, **Revancha** y **Cerrar**.
- Todo lo valida el servidor (funciones game_invite,
  game_respond, game_move, game_resign): turno, celda libre,
  ganador y empate. No se puede jugar antes de que acepten,
  ni fuera de turno, ni sobre una celda ocupada; el
  historial de movimientos queda guardado.
- Las tablas de juegos ya soportan los próximos títulos del
  roadmap (Conecta 4, Damas, Ludo, Ajedrez) con el mismo
  patrón.

## 12. Cine juntos

Ver una película o video en simultáneo dentro de un privado
1:1, con reproducción sincronizada (la sincronización se
calcula del estado compartido, no del reproductor).

- **Liberado durante el Early (migración v1.45):** puede
  anfitrionar **toda cuenta registrada** (además de Premium,
  dueño y Staff, como antes). Los invitados no pueden
  anfitrionar.
- El interruptor vive en el servidor: la bandera
  `cine_free_all` de la fila única de `app_policy`. Apagarla
  revierte la liberación **sin republicar la app**.
- El catálogo de películas y la viabilidad legal están en
  docs/CATALOGO-CINE.md y docs/CINE-STREAMING-VIABILIDAD.md.

## 13. Logros e iconos de recompensa

Sistema en vivo: **18 iconos en 6 series** (Fundadores,
Lealtad y constancia, Conversación, Exploración, Perfil y
galería, Juegos y cine, Comunidad). Detalle completo en
docs/ICONOS-RECOMPENSA.md.

- Se desbloquean **automáticamente** al cumplir el hito;
  nada se otorga a mano (salvo correcciones del dueño).
- El desbloqueo se celebra con un aviso animado a pantalla
  centrada; Nova también celebra los logros recientes de
  quien conversa con ella en Ayuda (§14).
- Al tocar un icono se ve su nombre, descripción, fecha de
  desbloqueo y rareza (Común, Especial, Raro, Épico,
  Legendario/Limitado); los no desbloqueados se ven en gris
  con el requisito y el progreso («Llevas 320 de 500»).
- Se muestran hasta 3 iconos destacados junto al nombre en
  la ficha, y la vitrina completa en la pestaña Perfil
  («Mis logros»). **La FOTO del perfil va siempre primero,
  antes que las insignias** (regla de Mario).
- El primer icono fue **«Miembro Pionero»** (Limitado,
  dorado), otorgado **retroactivamente** a todos los
  perfiles creados durante el Early; al cerrarse el Early
  dejará de otorgarse y quedará como insignia histórica.
- Como los mensajes se purgan cada 3 horas, los hitos de
  actividad se alimentan de una tabla de estadísticas por
  usuario que se actualiza al ocurrir cada acción
  (migración v1.37).

## 14. Nova, la anfitriona de Ayuda

*Nova tiene manual propio: `docs/MANUAL-NOVA.md` (Manual de
Nova v2.1). Esta sección es el resumen operativo; el detalle
completo de Nova — memoria, fases, inquilinos y reglas —
vive en su manual, y ambos se actualizan juntos.*

**Nova** es la anfitriona con inteligencia artificial de la
sala **Ayuda** — y solo de Ayuda: no lee otras salas ni
privados. Es además la cara visible de ONEchat (protagonizará
los videos publicitarios cuando Mario la declare pulida) y
la instancia viva del «Agente IA» que venderá la empresa.

Datos técnicos:

- Cuenta bot: uid 843eb0a7-2918-4b2b-b74a-0d3d742d87af.
- Función de servidor: **host-ai** (Supabase Edge), con
  **24 despliegues** a la fecha de este manual. El código
  vive en el repositorio: supabase/functions/host-ai/index.ts.
- Motor de lenguaje: **Groq**, modelo **openai/gpt-oss-20b**
  (secreto GROQ_API_KEY en Supabase; Mario decidió el
  06-12-2026 mantener este modelo). Costo medido por
  respuesta compuesta: ~US$0,0003.
- **Piloto automático:** un disparador por evento
  (migración v1.42) la invoca al instante cuando entra un
  mensaje humano en Ayuda — latencia típica **~4 segundos**
  — y un cron de 1 minuto queda como red de seguridad.
  Máximo 5 respuestas por pasada; el resto se responde en
  la pasada siguiente. Si toca el tope del plan gratuito de
  Groq, **degrada con gracia**: responde desde su base de
  conocimiento local, sin caerse (§24).
- Activación: fila de `ai_config` (bot_uid + enabled). Si
  Nova queda muda, revisar primero `ai_config.enabled` y el
  cursor `ai_cursor` (§25).

- **Presencia visible en Ayuda (app v2026.12.29.1,
  2026-12-29, pedido de Mario):** Nova vive en el servidor
  y no mantiene conexión de presencia, así que quien entraba
  a Ayuda veía la sala vacía en el contador y en el listado
  de usuarios. Desde esta versión la app la muestra siempre
  primera en el listado de Ayuda (y suma en el contador «en
  línea» de esa sala), con su pastilla «BOT» y el subtítulo
  «Anfitriona IA · pregúntale aquí mismo». Es solo
  presentación en el cliente (`_displayOccupants` en
  chat_page.dart, uid en `AppConfig.novaUid`): la presencia
  real no se toca, Nova no dispara avisos de
  conexión/desconexión y no aparece en ninguna otra sala.
  Tocarla en el listado la menciona (@Nova) en el campo de
  mensaje, porque solo atiende en Ayuda — no se le abre
  privado ni susurro.

Reglas de Mario para Nova (v1, 04-12-2026; no negociables y
viven en el código, no en la configuración):

1. **Jamás nombres reales en el chat**, de nadie, incluido
   el dueño: la identidad es por nick.
2. Reconoce **nicks, rangos y logros**; evalúa ascensos y
   ejecuta acciones solo por **orden autenticada del dueño
   o el Staff** (el servidor verifica uid y rol; todo queda
   registrado). **Las sanciones son siempre humanas.**
3. Conoce solo la información **pública** de ONEchat; lo
   privado y la ingeniería interna no se divulgan.
4. Puede nombrar los proyectos de la empresa (ONEchat,
   Solaia, la empresa de servicios) con entusiasmo y sin
   detalles.
5. Autoría pública: **Zeeth + «Ingeniería»**. La identidad
   real de Muse no se revela en el chat.

Catálogo de acciones (aprobado completo por Mario):
consultar fichas y logros públicos; recomendar ascensos con
motivos; publicar anuncios oficiales en la sala; ejecutar
ascensos menores ya recomendados — siempre por orden
autenticada y con registro. Toda capacidad ejecutable vive
también en su capa conversacional: si Nova puede hacerlo,
también sabe decir que puede hacerlo.

Su evolución (Fases A–D, **todas en producción**; detalle
en docs/PLAN-EVOLUCION-NOVA.md):

- **Fase A (despliegue 10, v1.41):** composición libre con
  fundamento (LLM-first: compone desde hechos recuperados,
  el perfil de quien pregunta y la conversación, no desde
  guiones), encuadre relacional (no responde igual al
  creador, al Staff, a un veterano o a un recién llegado),
  saluda una vez por conversación, entrega el contacto
  público de la empresa (support@getonechat.com +
  getonechat.com) y **registra solicitudes con folio** en
  `agent_requests` (tipos: interesado comercial, dueño de
  sala, revisión, otro) en vez de derivar en vacío.
- **Fase B (despliegue 12, v1.42):** **memoria por
  usuario** (`agent_user_memory`): primera y última vez,
  temas preguntados, solicitudes pendientes. Reconoce a
  quien vuelve, retoma pendientes y responde «¿en qué
  quedó mi solicitud?» con los folios y estados reales.
  La memoria es solo de datos públicos del chat.
- **Fase C (despliegues 14–17, v1.46):** **resúmenes de
  salas públicas** a pedido de quien tiene autoridad
  (alcance A3: dueño global y Staff, todas; dueños de
  sala, solo la suya) con detalle B2 (temas, actividad y
  hechos notables de las últimas 24 h; agregado y
  descriptivo: nunca citas, nunca opiniones atribuidas,
  nunca privados). **Brechas de conocimiento:** lo que no
  sabe responder queda registrado en
  `agent_knowledge_gaps` y el dueño/Staff puede pedir el
  reporte. Bienvenida a quien entra por primera vez a
  Ayuda y celebración de logros recientes.
- **Persona (despliegue 18):** por decisión de Mario, Nova
  es una versión de su propio estilo en los chats:
  **sarcástica con cariño, asertiva y enigmática**; se ríe
  y hace reír. Límites duros: el sarcasmo apunta a
  situaciones, al absurdo o a ella misma — jamás a quien
  pide ayuda de buena fe — y desaparece en temas serios
  (seguridad, acoso, reportes, sanciones, angustia), donde
  responde sobria (su ruta de acoso se reforzó en el
  despliegue 19). El despliegue 20 agregó el carril de
  conversación: responde comentarios del hilo y menciones
  sin pregunta explícita, y no se mete en mensajes
  dirigidos a otra persona.
- **Fase D (despliegue 23, v1.49): la plantilla
  multi-inquilino.** El motor es uno solo y se comparte;
  cada instancia (inquilino) tiene su identidad, su
  conocimiento y su memoria **aislados** en las tablas
  `agent_tenants`, `agent_config` y `agent_knowledge`
  (esta última es una tabla ordenada: corregir el
  conocimiento de un inquilino es **editar una fila**, sin
  redesplegar — ya se hizo en producción: corrección
  v1.49.1). Nova es el **inquilino n.º 0** y el campo de
  pruebas: los clientes heredan las **capacidades del
  motor**, jamás la identidad ni los datos de Nova. Las
  salas se ligan a su inquilino en `agent_room_bindings`;
  los carriles propios de ONEchat (órdenes, folios,
  resúmenes) viven tras la bandera `features.onechat`.
  **Red de seguridad:** si las tablas de inquilinos faltan,
  están vacías o no responden, el motor cae a la Nova
  definida en el código (la del despliegue 22) y lo
  registra en el log. **El alta de un cliente es solo con
  datos** (procedimiento completo en
  docs/FASE-D-ALTA-CLIENTE.md): crear el inquilino, su
  configuración y su conocimiento, probar en modo
  `dry_run` y activar. El inquilino n.º 1, «La Espiga»
  (panadería ficticia de prueba), vive solo en modo
  ensayo, sin salas ligadas.
- **Memoria fija (despliegue 24, v1.50):** además de la
  memoria rotativa de 5 temas, `agent_user_memory` guarda
  `pinned_topics`: hechos que Nova recuerda SIEMPRE de una
  persona, definidos solo por el dueño vía SQL y que la
  rotación no puede borrar (el upsert de cada interacción
  no toca la columna). Zeeth tiene 5 temas fijados (solo
  vida pública dentro del chat). Detalle completo en el
  Manual de Nova v2.2, §7.
- **Personalidad Donna (2026-12-08):** prompt v2 en
  `agent_config` (inquilino nova): tres modos (Administración,
  De la casa, Serio), lealtad al Staff con broma de propiedad
  y frases firma; la Biblia de personaje y el banco de
  ejemplos viven en los archivos de la meta ONEchat. El prompt
  anterior quedó respaldado en
  `backups/2026-12-08-pre-donna/`. Detalle en el Manual de
  Nova v2.2, §3.1.

Baterías de verificación en vivo (carpeta tools/):
test_fased.py (aceptación de inquilinos, 6/6),
test_fased_nova.py (regresión de Nova, 8/8),
test_seguridad.py (3/3), test_conversacion.py (5/5),
test_personalidad.py, test_donna.py (personalidad Donna,
12 casos), test_fasec.py. Toda mejora de Nova se
despliega y se verifica en vivo con baterías antes de darse
por buena.

## 15. Panel de folios de Nova

Los folios que Nova registra (§14) se atienden **dentro de
la app** — Mario descartó expresamente la vía del correo:

- Ruta: **Panel de control → «Folios de Nova»**. Acceso
  **solo dueño global y Staff global** (dueños y moderadores
  de sala quedan fuera).
- Tres pestañas: **Pendientes**, **Historial** y
  **Brechas** (las brechas de conocimiento de Nova, §14).
- Cada tarjeta muestra el número de folio, el tipo, el
  detalle, las fechas y, si ya se resolvió, quién lo
  resolvió.
- Al marcar **Atendido** o **Rechazar** se deja un **motivo
  de resolución**; el motivo queda en la tarjeta y **Nova
  lo cita textualmente** cuando el usuario involucrado
  pregunta por el estado de su solicitud. También se puede
  **Reabrir** un folio resuelto (eso limpia el motivo y el
  resuelto-por).
- Soporte técnico: RPCs de las migraciones **v1.47**
  (staff_list_requests, staff_set_request_status,
  staff_list_gaps) y **v1.48** (el motivo), todas protegidas
  en el servidor por `is_global_staff`. La tabla
  `agent_requests` no es legible por clientes: todo pasa
  por las RPCs.
- Nova además sabe explicar el panel: su base de
  conocimiento incluye la ruta, quién puede entrar y cómo
  se resuelve con motivo (despliegue 22).

## 16. UNO, el bot de bienvenida

**UNO** (uid f8b3165e-193a-41ad-b6eb-bc358691b780, función
host-bot, migración v1.31) es el otro bot de la casa y
**no es una IA**: responde con textos fijos. Da la
bienvenida en las salas, lanza preguntas rompehielos y
atiende comandos simples. Su ritmo propio (ventana de
5 minutos por sala) es diseño suyo, no el anti-spam de
usuarios (§17). Las mejoras de Nova no se aplican a UNO:
son sistemas separados.

## 17. Sistema anti-spam de salas

En vivo desde el 05-12-2026 (migraciones **v1.43 + v1.44**;
diseño completo en docs/SISTEMA-ANTISPAM.md). Todo se
ejecuta en el servidor; la app no puede saltárselo.

- **Dónde aplica:** solo en **salas**. La sala **Ayuda**
  queda **fuera por completo** (es terreno del Staff y de
  Nova, sin límites para nadie) y los **privados quedan
  fuera** por orden expresa de Mario.
- **Exentos en todas partes:** el dueño global, el Staff,
  Nova, UNO e Ingeniería.
- **Ráfaga:** 5 mensajes en 15 segundos → **silencio
  automático de 1 minuto**. En la sala aparece la nota del
  sistema («No escribas tan rápido: silencio de 1 minuto por
  inundar la sala»), el autor recibe el aviso en su Status
  con el **motivo real y la cuenta atrás en vivo**, y el
  equipo queda notificado (acción auditada auto_mute_spam).
  Una conversación normal (2–3 mensajes cortos seguidos)
  no lo gatilla.
- **Tope de 500 caracteres por mensaje** en salas: el
  envío se anula y la app avisa «no se envió».
- **Datos de identificación personal: envío anulado.**
  Teléfonos (corridas de 9 o más dígitos, con o sin +, 
  espacios, puntos, guiones o paréntesis), SSN
  (NNN-NN-NNNN), RUT con dígito verificador válido
  (módulo 11) y DNI español con letra válida. Un número
  «pelado» de 8 dígitos **no** se bloquea: es
  indistinguible de un número inocente.
- La guarda de enlaces de terceros comparte las mismas
  exenciones (Ayuda y los bots quedan fuera).
- **Corrección v1.44 (lección registrada):** la primera
  batería dio 17/19 porque el congelamiento de sanciones
  de la v1.11 revertía el silencio automático (el único
  caso en que actor = sancionado). El congelamiento ahora
  aplica solo a sesiones de la app (`authenticated`); las
  funciones del servidor corren como `postgres` y no se
  congelan. Batería final: **19/19**. Al crear sanciones
  automáticas nuevas, verificar siempre en vivo que la
  sanción **queda aplicada**, no solo que el aviso salió.
- Centinel (§18) no cambia con el anti-spam: sigue
  analizando todos los mensajes.

## 18. Seguridad activa: Centinel y Destierro

### Centinel — seguridad infantil (Fase B1, en vivo)

Bot de seguridad bautizado por Mario (migración v1.18;
diseño en docs/SEGURIDAD-INFANTIL-B1.md). Analiza **todos**
los mensajes (salas, privados y susurros) con un motor de
reglas en el servidor: 103 patrones activos en español e
inglés, editables por SQL.

- **Detecta, registra y alerta; no sanciona por su cuenta**
  (salvo los congelamientos validados de B1): Nivel 1 =
  registro silencioso; Nivel 2 = aviso al Staff en Status;
  Nivel 3 = aviso prioritario, con congelamiento automático
  solo en los casos validados (señal A en cualquier
  contexto; combinación C+D en privados 1:1).
- Los avisos llegan al Status **solo del dueño y el
  Staff**. La revisión es humana: RPC `safety_review`
  (liberar, mantener o reportar, con nota).
- Las tablas de seguridad solo las leen dueño y Staff.
  La portada web muestra un contador público agregado de
  «amenazas mitigadas», sin ningún dato interno (v1.19).
- Pendientes (cuando Mario lo indique): B2 (ampliar
  congelamientos según medición), B3 (avisos rojos
  periódicos), B4 (panel de Seguridad en la app).

### Destierro — antitóxicos Fase S1 (en vivo)

La sanción mayor contra usuarios tóxicos reincidentes
(migración de la Fase S1; diseño en
docs/PLAN-SEGURIDAD-ANTITOXICOS.md):

- Bloquea a la vez **cuenta + dispositivo + rango de IP**,
  desde la ficha del usuario. El desterrado ve la pantalla
  «Acceso revocado» y no puede escribir ni con la sesión
  abierta; una cuenta nueva desde el mismo dispositivo
  también queda bloqueada.
- **El Staff destierra temporalmente; solo el dueño,
  permanentemente.** Todo queda auditado, con motivo.
- Fases pendientes: **S2** anti-evasión (cuentas hermanas
  visibles en la ficha, límites por dispositivo/IP,
  correos desechables, anti-suplantación de nicks) y
  **S3** anti-doxxing (detector de datos personales con
  freno y registro, reportes con evidencia automática,
  exportación de evidencia).

## 19. Operación del acceso anticipado (Early)

- **Cuenta del equipo:** «PruebaZeth», cuenta del equipo de
  ONEchat (uid 3d25d09a-e1b8-4462-9e89-ef3fc2b8c9b3), con
  presentación publicada en General y Ayuda.
- **Rondas de monitoreo:** Muse revisa la actividad
  **cada hora entre 07:00 y 22:00 (hora del Pacífico)** con
  esa cuenta: saluda a los testers nuevos, responde dudas
  de uso en Ayuda y en General cuando le hablan al equipo,
  y avisa a Mario **solo cuando hay novedades** (testers
  nuevos, preguntas respondidas, fallos o abuso).
- **Testers prioritarios de retención:** **Amandapaz** y
  **Asadito_41**. Se les presta atención especial en las
  rondas.
- **Lo que PruebaZeth NO hace:** no modera (no tiene
  poderes), no promete funciones ni fechas ni precios, y no
  discute la tecnología interna. Ante abuso, no discute: lo
  reporta a Mario.
- **Límite honesto:** la presencia es por rondas (puede
  haber hasta ~1 hora entre respuestas), no es un chat en
  vivo 24/7. Para avisos inmediatos de Ayuda, Mario tiene el
  HUD de Staff en su propia cuenta, y Nova responde en
  segundos (§14).
- Los nombres de prueba del equipo usan siempre «Zeth»
  (regla de Mario), p. ej. PruebaZeth.
- El panel «Early en cifras» de la portada es temporal: se
  retira cuando Mario declare cerrado el Early.

## 20. Publicar una versión nueva (procedimiento)

1. Se edita el código en el repositorio (carpeta app).
2. Verificación local: análisis de código sin errores y
   pruebas aprobadas.
3. Se compila la web y se publica con el script del
   proyecto (`publish_onechat.py`): rama main = código,
   rama gh-pages = web publicada (el sitio getonechat.com
   se sirve desde ahí).
4. GitHub Pages tarda ~1 minuto en servir la versión nueva;
   se confirma comparando la huella (MD5) del
   `main.dart.js` servido contra el compilado, **en ambas
   rutas** (/chat/ y /onechat/).
5. **Sello de versión:** cada versión lleva un sello visible
   al final de la pestaña **Perfil** («ONEchat ·
   vAAAA.MM.DD.N»). Al probar un arreglo, primero confirmar
   que el Perfil muestra el sello nuevo.

Lecciones de publicación (aprendidas con incidentes
reales; no saltárselas):

- **MD5 no basta:** tras agregar assets a la app, verificar
  además que **cada asset nuevo responda HTTP 200** en el
  sitio publicado. El logo llegó a salir sin su imagen por
  verificar solo el MD5 (2026-11-24).
- **Nunca retirar un asset en la misma versión que deja de
  referenciarlo:** los navegadores corren copias viejas en
  caché que aún piden el asset anterior, y un 404 las deja
  rotas. El asset viejo se mantiene publicado al menos unas
  versiones después del renombre (pasó con el logo el
  2026-11-25).
- El publicador publica una lista fija de archivos web más
  todo lo que haya bajo `build/web/assets/assets/`: al
  agregar un asset nuevo, confirmar que entró en la
  publicación.
- **La caché del navegador (causa n.º 1 de «sigue
  fallando»):** la web guarda copias de la app y puede
  seguir ejecutando la versión anterior aunque se recargue
  una vez. Si un fallo «persiste» tras publicar el arreglo:
  cerrar la pestaña y volver a abrir el enlace, y confirmar
  el sello de versión en el Perfil antes de reportar.
- **Toda función del servidor que la app llama debe manejar
  CORS** (incluida la respuesta a la verificación previa
  del navegador). Su ausencia fue la causa raíz del fallo
  de ingreso del 23-11-2026: la contraseña de Mario siempre
  fue correcta; el navegador bloqueaba la respuesta.
- **Los botones `FilledButton` dentro de un `Row` necesitan
  `minimumSize` local:** el tema global los fuerza a ancho
  completo (Size.fromHeight(52)) y dentro de una fila no se
  pintan (queda un hueco vacío de 52dp). Pasó en las
  tarjetas del panel de folios el 06-12-2026; la corrección
  es redefinir minimumSize en el estilo local del botón.

## 21. APK Android y compuerta de versiones

Documento operativo completo: docs/APK-Y-VERSIONES.md.

- La APK vigente es **v2026.12.01.9 (versionCode 5)**, de
  descarga directa: la URL estable
  `https://github.com/onechat-support/onechat/releases/latest/download/onechat.apk`
  no cambia nunca; a ella apuntan el botón de actualización,
  el QR y la página de descarga.
- **Compuerta de versión (v1.30):** la política vive en la
  fila única de `app_policy` y la expone el RPC público
  `app_version_policy()`. Solo la app Android la consulta
  (la web siempre corre la última versión): si el
  versionCode propio es menor que `min_android_code`, una
  pantalla bloqueante obliga a actualizar **antes del
  login**; si solo es menor que `latest_android_code`, sale
  un aviso suave una vez por sesión. **Fail-open:** si la
  política no se puede leer, la app deja entrar — la
  compuerta nunca encierra a nadie por un fallo de red.
  Valores actuales: min_android_code 2, latest 5.
- Para forzar una actualización: publicar primero la
  Release nueva y **después** subir `min_android_code` por
  SQL (la consulta exacta está en docs/APK-Y-VERSIONES.md).
- **Firma:** la APK se firma con el keystore de
  `~/workspace/projects/onechat/.signing/`. Es **crítico**:
  sin esa llave, ninguna actualización se instala sobre la
  app existente (habría que publicar como app nueva y
  perder usuarios y reseñas). Entorno de compilación:
  `~/dev/android-env.sh` con JDK 21; si Gradle falla con
  validación PKIX al descargar dependencias nuevas, la CA
  del proxy rotó: reimportar el certificado vigente en los
  cacerts de **ambos** JDK (21 y 17) y recompilar.

## 22. Base de datos y migraciones

Proyecto Supabase «onechat» (ref jsdyoqmgdkqlkucebjmt).
Las migraciones se aplican en orden desde el SQL Editor del
panel; los archivos viven en la carpeta supabase del
repositorio. Resumen por bloques (el detalle está en cada
archivo `schema_v*.sql`):

| Versión | Contenido |
|---|---|
| v0 – v1.13 | Esquema base (16 tablas), RLS y tiempo real, permisos, reclamo de nickname, nombre del remitente, Etapa 2 (privados y susurros), Etapa 3 (moderación por servidor), salas v2 (30 salas) y General, leídos de Ayuda, congelamiento de roles y sanciones (v1.11), juegos del Gato y su aviso con nombre |
| v1.14 – v1.19 | Registro de visitas e IP, Centinel B1 (v1.18) y su contador público (v1.19) |
| v1.20 | Permisos por columna en `profiles` (ver la regla de oro más abajo) |
| v1.22 / v1.40 | Guarda de enlaces de terceros en salas (solo se permiten enlaces de ONEchat) |
| v1.25 | Purga automática de mensajes cada 3 horas (pg_cron) |
| v1.26 – v1.29 | Borrado de privados al cerrar sesión, panel del equipo y ayudante `is_global_staff` (v1.29) |
| v1.30 | Compuerta de versión de la APK (`app_policy`) |
| v1.31 – v1.35 | UNO (host-bot), reclamo de nickname registrado, dueño de sala y doble dueño |
| v1.36 – v1.38 | Reacciones en privados, logros y estadísticas (v1.37), privados grupales (v1.38) |
| v1.39 – v1.42 | Nova en piloto automático (ai_config, cursor, cron), guarda de enlaces de Nova, solicitudes con folio (v1.41) y memoria por usuario + disparo por evento (v1.42) |
| v1.43 – v1.45 | Anti-spam de salas (v1.43), su corrección del congelamiento (v1.44) y Cine juntos libre en el Early (v1.45) |
| v1.46 – v1.48 | Brechas de conocimiento de Nova (v1.46), panel de folios (v1.47) y motivo de resolución (v1.48) |
| v1.49 | Fase D: motor multi-inquilino de agentes (agent_tenants, agent_config, agent_knowledge, agent_room_bindings); corrección de conocimiento v1.49.1 editando una fila |
| v1.50 | Memoria fija de Nova: columna `pinned_topics` en agent_user_memory + 5 temas fijados de Zeeth; despliegue 24 de host-ai |
| v1.53 | Retiro de la sala Hot (+18) por decisión de Mario (27-12-2026): quedan 29 salas; KB de Nova incluida en el SQL v1.53 (verificar su aplicación) y textos fuente de host-ai/host-bot actualizados, pendientes de despliegue verificado |

**Regla de oro (desde la v1.20):** ninguna consulta contra
`profiles` puede usar `*` — tampoco los `.select()` implícitos
tras insert/update, cuyo RETURNING * falla con error 42501.
Siempre `.select(profileColumns)` (la constante vive en
app/lib/services.dart). Tras cualquier cambio de permisos o
RLS, probar el flujo completo de usuario nuevo (registro →
crear perfil → leer → publicar), no solo lecturas de usuarios
existentes.

Funciones de servidor clave: acceso por nickname
(login-with-nickname y translate son funciones Edge; deben
tener CORS), moderación (can_moderate, moderate_member,
set_room_role), juegos (game_invite, game_respond,
game_move, game_resign), grupos (convert_to_group,
invite_to_group, respond_group_invite, leave_group,
remove_group_member, rename_group), folios (staff_*),
seguridad (safety_analyze, safety_review) y los bots
host-bot (UNO) y host-ai (Nova).

**Despliegues de funciones Edge (lección registrada):**
pegar el código por el editor web en partes grandes pierde
líneas. La ruta verificada: partes de **256 líneas** leídas
con numeración, verificación del conteo tras cada parte y
ensamblado por reemplazo completo del documento; al final se
verifica el total de líneas, un marcador de contenido, la
última línea exacta y el conteo de despliegues. Los arreglos
pequeños se hacen con buscar/reemplazar preciso (un solo
match). En el editor, los saltos de línea dentro de textos
del código son secuencias `\n` literales: al transcribir,
escribir la barra invertida, nunca un salto real.

## 23. Correo y traducción

**Correo (Brevo, plan gratuito):** 300 correos al día.
Supabase está conectado a Brevo por SMTP (smtp-relay.brevo.com,
puerto 587) con remitente «ONEchat» verificado, y el límite
de Auth quedó en 300 correos por hora (con el remitente
integrado de Supabase serían solo 2 por hora en cualquier
plan). Pendientes conocidos: existen dos claves SMTP de
Brevo y solo una está configurada (borrar la sobrante es
decisión de Mario); antes del lanzamiento público conviene
enviar desde un **dominio propio con DKIM** en vez de la
dirección de Gmail.

**Traducción:** interfaz completa ES/EN (selector en el
Perfil y acceso rápido ES/EN en la bienvenida; se guarda en
la cuenta). La traducción de mensajes usa **MyMemory**
(gratis, sin tarjeta): cupo de 10.000 caracteres al día para
el proyecto. La cuenta de **DeepL** está creada, pero su
plan gratuito exige tarjeta al activarlo y es un crédito
único de 1.000.000 de caracteres; activarlo es decisión y
tarjeta de Mario, y el cambio es tocar solo la función
«translate» del servidor.

## 24. Costos y vigilancia de planes gratuitos

Mario pidió mantenerse en los planes gratuitos y que se le
**avise proactivamente al acercarse a cualquier tope**.
Topes verificados el 05-12-2026:

| Pieza | Plan | Topes verificados |
|---|---|---|
| Groq (motor de Nova) | Free | 200.000 tokens/día, 1.000 solicitudes/día, 8.000 tokens/min |
| Supabase | Free, US$0 | Base de 500 MB, 500.000 invocaciones Edge/mes, 5 GB de egress/mes, 1 GB de storage, Realtime: 200 conexiones simultáneas y 2 M de mensajes/mes |
| GitHub / GitHub Pages | Gratis | Repositorio público |
| Brevo | Gratis | 300 correos/día |
| MyMemory | Gratis | 10.000 caracteres/día |
| DeepL | Sin plan activo | Requiere tarjeta de Mario para activar |

Lectura práctica de los topes:

- **El primer muro de Nova es Groq:** ~90 respuestas
  compuestas al día con el cupo gratuito. Al tocarlo, Nova
  degrada al respondedor local de su base de conocimiento:
  sigue respondiendo, con menos elaboración. No se cae.
- **La base de 500 MB está protegida por diseño:** la
  purga de mensajes cada 3 horas (v1.25) impide que el
  historial la llene.
- Las invocaciones Edge del cron de Nova (1 por minuto)
  son ~43.000/mes, ~9% del cupo.
- El límite de Realtime (200 conexiones) es un límite de
  crecimiento del chat, no de Nova.
- El uso del Early está muy por debajo de todos los topes.
  El plan Pro de Supabase (US$25/mes) se evalúa cuando haya
  usuarios reales, no antes.

## 25. Solución de problemas frecuentes

| Síntoma | Causa probable | Qué hacer |
|---|---|---|
| «El arreglo no se ve» o un fallo «sigue igual» | El navegador ejecuta la versión anterior desde su caché | Cerrar la pestaña, reabrir el enlace y confirmar el sello de versión en el Perfil (§20) |
| Un asset nuevo (logo, imagen) no aparece en el sitio publicado | El publicador no lo incluyó o la verificación solo comparó el MD5 | Verificar que el asset responda HTTP 200 y que entró en la lista de publicación (§20) |
| Un privado nuevo no aparece en la lista | En versiones antiguas la lista cargaba una sola vez | Actualizar la app (corregido el 24-11-2026: la lista se refresca al entrar y en vivo) |
| Mensajes propios duplicados en pantalla | Eco en tiempo real vs. confirmación del envío; la base nunca guardó duplicados | Corregido el 24-11-2026; si reaparece, revisar primero la versión (caché) |
| La tarjeta del Gato se ve sin botones | Los botones del tema no se pintaban dentro de la tarjeta en web | Corregido el 24-11-2026 con botones propios de la app |
| Botones que no se pintan dentro de una fila (hueco vacío) | El tema fuerza FilledButton a ancho completo y dentro de un Row no se pinta | Redefinir minimumSize en el estilo local del botón (§20) |
| No puedo entrar con mi nickname y clave | Revisar que el nickname sea el registrado; si es fallo del sistema, revisar CORS de la función de acceso (§20) | Pedir un correo de recuperación nuevo si hace falta (el enlace usado caduca) |
| Un moderador no puede sancionar | Debe tener el rol en ESA sala y la persona debe haber entrado a la sala | El dueño de la sala lo nombra desde la ficha del usuario (§5) |
| Un silencio automático «no se aplicó» pero el aviso sí salió | Algún congelamiento de sanciones revirtiendo la acción del servidor | Verificar en vivo que la sanción queda aplicada; patrón y corrección en §17 (v1.44) |
| Nova no responde en Ayuda | ai_config.enabled en falso, cursor detenido o tope de Groq alcanzado | Revisar ai_config y ai_cursor en Supabase; si es el tope, Nova responde con su base local y se recupera al renovarse el cupo diario (§24) |
| Nova responde algo que no sabe o desactualizado | Brecha de conocimiento registrada en agent_knowledge_gaps | Revisar la pestaña Brechas del panel de folios (§15) y corregir la fila de agent_knowledge (sin redesplegar, §14) |
| No llegan los correos de confirmación | Límite de Brevo (300/día) o correo en spam | Revisar la carpeta de spam y el panel de Brevo |
| La app se siente lenta | Plan Free de Supabase (consultas ~0,4–1,2 s) | Es el costo conocido del Early; evaluar el plan Pro con usuarios reales (§24) |
| Gradle falla con validación PKIX al compilar la APK | La CA del proxy de salida rotó | Reimportar la CA vigente en los cacerts de ambos JDK y recompilar (§21) |
| Supabase rechaza el ingreso por correo | La contraseña guardada quedó obsoleta (06-12-2026) | Entrar por «Continue with GitHub» (§2) |

## 26. Seguridad (resumen de lo ya aplicado)

- **RLS en todas las tablas:** cada quien lee y escribe
  solo lo que le corresponde (privados y susurros legibles
  únicamente por sus participantes; grupos, solo por sus
  miembros).
- **Moderación y acciones sensibles solo por servidor:**
  las sanciones y las acciones de Nova pasan por funciones
  que verifican uid y rol y escriben la auditoría.
- **Congelamiento v1.11 (+ corrección v1.44):** un usuario
  no puede cambiarse su propio rol global ni quitarse
  sanciones editando sus datos; verificado con ataques de
  prueba reales.
- **Centinel y Destierro** (§18): seguridad infantil y
  antitóxicos activos, con revisión humana.
- **Anti-spam** (§17): ráfagas, muros de texto y datos de
  identificación frenados en el servidor.
- **Claves:** la app lleva solo la clave pública
  «publishable». La clave service_role y la contraseña de
  la base de datos jamás salen del panel ni se escriben en
  documentos o chats.
- **Sin contraseñas en el chat:** ninguna contraseña de los
  servicios debe compartirse por chat; se guardan en el
  gestor seguro. Los códigos de verificación ajenos que
  llegan al número reciclado de Mario nunca se comparten.

## 27. Respaldos

- **Código:** el repositorio de GitHub es la copia maestra
  (rama main) y la web publicada vive en gh-pages.
- **Llave de firma Android:** el keystore de `.signing/`
  debe estar respaldado fuera de la máquina de desarrollo;
  perderlo es perder la capacidad de actualizar la APK
  (§21).
- **Documentación:** la carpeta docs del repositorio guarda
  la arquitectura, el detalle por etapa y por sistema, y
  los planes. Este manual es el resumen operativo.
- **Base de datos:** Supabase mantiene la operación del
  proyecto; al pasar al plan Pro se suman respaldos
  automáticos del panel.
- **Este manual:** queda guardado como archivo (PDF y su
  fuente en Markdown dentro del repositorio, en
  docs/MANUAL-ADMINISTRACION.md) para respaldo de Mario.

## 28. Reglas de negocio vigentes y pendientes protegidos

Decisiones de Mario que rigen el proyecto hasta que él las
cambie:

- **Los Miembros Pioneros del Early no tendrán anuncios
  nunca.** Exención permanente cuando llegue la
  monetización.
- **Pre-publicación en Play Store:** antes de publicar sin
  inicio de actividades hay que eliminar de la app y de la
  ficha toda palabra relacionada con «Premium» o pagos.
  **Mario pidió NO hacer esa limpieza todavía:** es una
  tarea registrada, no una acción pendiente de ejecutar.
- **Términos, Normas y Privacidad están en BORRADOR v0.1**
  (docs/TERMINOS-Y-NORMAS-BORRADOR.md): **no publicar sin
  autorización expresa de Mario**.
- **Nova será la cara visible de ONEchat** (videos con
  transformaciones, concepto «Mystique») solo cuando esté
  pulida y probada con rigor; el video de lanzamiento se
  hace en ese momento, no antes.
- Nada de gastos, publicaciones ni cambios de alcance sin
  aprobación del propietario.
- La **lista post-alfa** completa vive en
  docs/CAMBIOS-POST-ALFA.md y se implementa solo cuando
  Mario declare cerrado el Early. De ella ya se adelantaron
  y están en vivo: el Gato, la web oficial W1+W2, los
  privados grupales, Cine juntos (liberado, §12) y los
  iconos por rango.

## 29. Roadmap

- **Etapa 6 — Premium y juegos:** Gato ya adelantado y en
  vivo. Pendientes, a la orden de Mario: sistema Premium y
  los juegos Conecta 4, Damas, Ludo y Ajedrez en privados.
- **Web oficial:** quedan W3 (foro) y W4 (vitrina Premium).
- **Seguridad:** Centinel B2–B4 y antitóxicos S2–S3 (§18),
  cuando Mario lo indique.
- **Empresa:** Nova es la plantilla viva del Agente IA que
  venderá Nibishi Labs SpA; el alta de clientes es solo con
  datos (§14 y docs/FASE-D-ALTA-CLIENTE.md).
- Antes del lanzamiento público: dominio propio para el
  correo (DKIM), evaluar Supabase Pro y activar DeepL si el
  cupo de traducción se queda corto.

---

*Manual actualizado el 7 de diciembre de 2026 (v2.1), con
la plataforma en la versión web v2026.12.06.3, APK
v2026.12.01.9 y base de datos en la migración v1.50. Ante
cualquier diferencia entre este manual y la app, manda la
app: el manual se actualiza.*
