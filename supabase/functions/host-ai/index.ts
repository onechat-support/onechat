// ONEchat — host-ai (v1.39 + identidad + acciones + capacidades
// + Fase A 2026-12-05): el motor de Nova, la anfitriona IA.
// + fiabilidad batería 4 (reclamos recuperables) 2026-12-05.
// + Fase B (memoria por usuario) y latencia por evento (v1.42).
// + Ayuda sin límites anti-spam para Nova (v1.43, 2026-12-05).
// + Fase C: resúmenes de sala con autoridad (A3/B2), brechas de
//   conocimiento, bienvenida de primera vez y celebración de
//   logros (migración v1.46, 2026-12-05).
// + Fase D (migración v1.49, 2026-12-06): la plantilla
//   multi-inquilino. Identidad, prompt, derivación y
//   conocimiento salen del código y pasan a datos por
//   inquilino (agent_tenants / agent_config / agent_knowledge,
//   salas ligadas por agent_room_bindings). Nova es el
//   inquilino n.º 0: su configuración sembrada es VERBATIM la
//   de este archivo, y si las tablas faltan o están vacías el
//   motor cae a las constantes en código de abajo (la misma
//   Nova) — una migración fallida no puede dejarla muda.
//   Los invariantes de Mario NO viven en la configuración: la
//   autoridad se verifica en el servidor por uid y rol, las
//   sanciones siguen humanas y los perfiles jamás exponen
//   nombres reales; eso es código, no datos del inquilino.
//
// Hermana de host-bot (UNO, v1.31). La despierta cada mensaje
// nuevo de Ayuda (trigger por evento, v1.42); pg_cron la invoca
// cada 1 minuto como red de seguridad (v1.39). En cada pasada,
// con el rol de servicio:
//  1) Lee mensajes nuevos de la sala Ayuda desde su cursor
//     (bot_state 'ai_cursor') y avanza el cursor SOLO sobre
//     mensajes resueltos: si una pasada se corta (tope interno
//     de 5 respuestas por pasada, contra timeouts), el resto
//     queda PENDIENTE para la próxima pasada, nunca se pierde
//     (corregido 2026-12-05: antes el cursor avanzaba igual
//     y la pregunta se descartaba en silencio). Idempotente:
//     ninguna respuesta se duplica entre pasadas.
//  2) Responde cuando alguien le pregunta: mención a «Nova» o
//     un mensaje con forma de pregunta sobre la app.
//  3) La respuesta sale de la base de conocimiento de ONEchat
//     (KB de abajo, construida desde los docs del proyecto).
//     Motor: Groq (nivel gratuito) si el secreto GROQ_API_KEY
//     está configurado; si no, el respondedor local por
//     palabras clave sobre la MISMA KB. Proveedor intercambiable
//     a Gemini cambiando solo askLLM().
//  4) Si no sabe o no es tema de la app, deriva amable al Staff
//     humano de la sala Ayuda.
//  5) Identidad y reconocimiento (términos de Mario, 2026-12-04):
//     sabe que ONEchat lo crearon Zeeth e Ingeniería (SOLO nicks,
//     jamás nombres reales), conoce los proyectos del equipo y
//     reconoce a quien pregunta (nick, rango, logros, conectados)
//     con datos en vivo.
//  6) Acciones del catálogo v1 (APROBADO COMPLETO por Mario el
//     2026-12-05): consultar fichas y logros públicos, recomendar
//     ascensos con motivos, anunciar mensajes oficiales y ejecutar
//     ascensos de sala (moderador; dueño solo por orden del dueño
//     global). Toda orden exige cuenta autenticada dueño/Staff
//     (verificado en el servidor por uid y rol, nunca por el
//     texto del nick) y queda registrada en bot_actions y, si
//     aplica, en mod_actions. Las sanciones siguen humanas.
//  7) Fase A (docs/PLAN-EVOLUCION-NOVA.md; orden de Mario el
//     2026-12-05 tras su veredicto «se siente muy como bot»):
//     la KB pasa a ser HECHOS que el modelo compone con su
//     voz (ya no guiones que recita), con encuadre relacional
//     (la respuesta depende de quién pregunta: creador, socia,
//     Staff, veterano, recién llegado), tarjeta de
//     personalidad (saluda UNA vez por conversación), contacto
//     público de la empresa con registro de interesados, y
//     registro de solicitudes con folio (tabla agent_requests,
//     migración v1.41) en vez de derivar en vacío. Cuando algo
//     no puede hacerse, explica el porqué y ofrece la
//     alternativa real.
//
// Reglas de oro (las de todos los bots de Mario): Nova se
// identifica siempre como IA, NUNCA modera ni sanciona ni
// promete funciones, y sus mensajes pasan por Centinel como
// los de cualquiera. Ignora los comandos con «!» (son de
// UNO). Sin topes anti-spam en Ayuda desde la v1.43: Ayuda
// es terreno del Staff y Nova responde sin límites.
import { createClient } from "jsr:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

// Sin constantes de límite: desde la v1.43 (directiva de Mario,
// 2026-12-05) la sala Ayuda es terreno del Staff y Nova no tiene
// topes anti-spam (ni por minuto, ni por usuario, ni por hora).
const AYUDA_ID = "a755b610-5c1f-4d35-92a5-0f9625962159";
const UNO_UID = "f8b3165e-193a-41ad-b6eb-bc358691b780";
const ZEETH_UID = "0a2c093a-59c5-42db-bb59-5c845b6b34f2";
const INGENIERIA_UID = "a6b09145-d761-49d6-9db5-3df586c36f6f";

// ---------- Base de conocimiento (solo ONEchat) ----------
// Construida desde docs/SALAS.md, docs/AYUDA-STAFF.md,
// docs/ICONOS-RECOMPENSA.md, docs/PRIVADOS-GRUPALES.md,
// docs/APK-Y-VERSIONES.md y docs/REPORTES-Y-CONDUCTA.md.
// `keys`: palabras que delatan el tema (sin tildes, minúsculas).
// `answer`: respuesta breve (2–4 líneas), estilo chat.
// Fase D: esta KB, el SYSTEM_PROMPT y la ESCALATION de abajo
// son hoy la configuración EN CÓDIGO del inquilino n.º 0 y el
// RESPALDO del motor: la migración v1.49 siembra exactamente
// estos textos en agent_config/agent_knowledge, y el motor
// los usa desde la base cuando existen. Si la base no
// responde, Nova sigue siendo Nova con estas constantes.
type KBEntry = { keys: string[]; answer: string };
const KB: KBEntry[] = [
  {
    keys: ["cambiar nick", "cambio mi nick", "cambiar mi nick",
      "cambiar nickname", "cambiar el nick", "otro nick",
      "editar mi nick", "cambiar de nick", "cambio de nick"],
    answer:
      `Para cambiar tu nick entra a tu Perfil y edítalo ahí ✏️ ` +
      `Debe tener de 3 a 20 caracteres (letras, números y guion ` +
      `bajo) y solo se puede cambiar una vez cada 7 días. Tus ` +
      `mensajes antiguos conservan el nick con el que los escribiste.`,
  },
  {
    keys: ["crear una sala", "crear sala", "hacer una sala",
      "nueva sala", "sala propia", "mi propia sala",
      "quiero una sala", "ser dueno de una sala",
      "ser dueño de una sala", "dueno de sala", "creo una sala",
      "crear mi sala", "abrir una sala"],
    answer:
      `Las salas de ONEchat son las 30 oficiales de la plataforma; ` +
      `no se crean salas nuevas desde la app 🌎 Si quieres ser ` +
      `dueño/a de una sala (por ejemplo la de tu país), lo asigna ` +
      `el dueño de la plataforma: pídelo aquí en Ayuda y el dueño ` +
      `puede ordenármelo a mí para aplicarlo en el acto. Como ` +
      `dueño podrás nombrar moderadores de tu sala.`,
  },
  {
    keys: ["salas hay", "cuantas salas", "lista de salas",
      "que salas", "qué salas", "organizacion de salas",
      "organización de salas"],
    answer:
      `Hay 30 salas 🌎: la General (la de entrada), esta de Ayuda, ` +
      `20 por país en Latino, Estados Unidos y Canadá, Europa, y ` +
      `las temáticas: Amistad, Encuentros, Debates, Pasiones y ` +
      `Hot (+18). Están todas en la pestaña Salas, agrupadas por sección.`,
  },
  {
    keys: ["logro", "logros", "icono", "iconos", "insignia",
      "medalla", "pionero"],
    answer:
      `Los logros son iconos que se desbloquean solos al cumplir ` +
      `hitos en ONEchat: hay 18, en 6 series 🏆 Los ves en tu ` +
      `Perfil, en «Mis logros»: toca un icono para ver su nombre, ` +
      `descripción y tu progreso. El primero es Miembro Pionero, ` +
      `para los perfiles creados durante el Early.`,
  },
  {
    // Panel de folios (v1.47 + motivo v1.48): pedido de Mario
    // (2026-12-06) — Nova debe saber explicar dónde está el
    // panel y cómo se usa, por si un miembro del Staff le
    // pregunta. El acceso real lo controla el servidor (solo
    // dueño + Staff global); explicar la ruta es público.
    keys: ["panel de folios", "folios de nova", "ver los folios",
      "donde estan los folios", "como veo los folios",
      "como veo las solicitudes", "solicitudes de nova",
      "resolver un folio", "como resuelvo un folio",
      "motivo de resolucion", "dejar un motivo",
      "panel de control", "brechas de conocimiento",
      "que no supo responder"],
    answer: `El panel de folios está en la app: Panel de control → ` +
      `«Folios de Nova». Solo lo ven el dueño y el Staff global. ` +
      `Ahí llegan las solicitudes que registro en Ayuda: ` +
      `intereses comerciales, pedidos de dueño de sala y ` +
      `revisiones. Tiene tres pestañas: Pendientes, Historial y ` +
      `Brechas (las preguntas que no supe responder). Para ` +
      `resolver un caso se toca «Atendido» o «Rechazar» en su ` +
      `tarjeta y se puede dejar el motivo de la resolución: ese ` +
      `motivo me queda registrado y se lo cuento al usuario ` +
      `cuando me pregunta por su solicitud. Los casos resueltos ` +
      `se pueden reabrir desde el Historial.`,
  },
  {
    // Seguridad personal: esta entrada DEBE ganar la
    // recuperación cuando alguien reporta acoso (batería de
    // personalidad 2026-12-05: sin ella, una usuaria acosada
    // recibió el tutorial de privados porque «mensajes
    // privados» era la única coincidencia). Claves largas y
    // numerosas a propósito: puntúan sobre cualquier otro tema.
    keys: ["acoso", "acosando", "acosan", "me acosa",
      "me está acosando", "me estan acosando",
      "acosando por mensajes", "acoso por mensajes",
      "acoso por privado", "hostiga", "hostigamiento",
      "me molesta un usuario", "me insulta", "me amenaza",
      "amenazas", "no me deja en paz", "me siento mal",
      "me hace sentir mal", "me persigue"],
    answer:
      `Si alguien te está acosando, actúa así: 1) Bloquéalo ` +
      `desde su ficha (opción Bloquear): dejan de verse entre ` +
      `ustedes al instante y nadie le avisa. 2) Repórtalo con ` +
      `el botón Reportar de su ficha: la evidencia queda ` +
      `adjunta sola y el Staff lo revisa. 3) No tienes que ` +
      `responderle ni seguirle la conversación. El Staff ` +
      `atiende esta sala y lee cada reporte. Nadie debería ` +
      `sentirse mal en ONEchat.`,
  },
  {
    keys: ["reportar", "reporte", "denunciar", "denuncia",
      "reporto", "report", "denunci"],
    answer:
      `Para reportar tienes tres caminos: el botón de bandera en ` +
      `la barra de la sala, el botón «Reportar» en tu Perfil, o ` +
      `«Reportar» en la ficha del usuario 🚩 Hay reportes de error, ` +
      `de usuario y de abuso de poder. No necesitas capturas: al ` +
      `enviar, el servidor adjunta solo la evidencia (los últimos ` +
      `mensajes de la sala).`,
  },
  {
    keys: ["bloquear", "bloqueo", "no quiero ver a", "silenciar a"],
    answer:
      `En la ficha de cada usuario tienes las opciones de bloquear ` +
      `y de reportar. Si lo bloqueas, dejan de verse entre ustedes ` +
      `y nadie le avisa. Y si la cosa es grave, mejor reporta: el ` +
      `Staff revisa con la evidencia del servidor. 🛡️`,
  },
  {
    keys: ["privado grupal", "grupo en privado", "grupo de privado",
      "invitar a un privado", "sumar gente", "grupo con amigos",
      "conversacion grupal", "conversación grupal"],
    answer:
      `Un privado 1:1 se puede convertir en grupo: dentro del ` +
      `privado, el botón de invitar suma personas (hasta 12 en ` +
      `total) 👥 Solo entra quien es miembro del grupo, y el ` +
      `creador puede ponerle nombre y retirar miembros.`,
  },
  {
    keys: ["privado", "mensaje directo", "dm", "hablar en privado",
      "mandar un privado", "escribir en privado"],
    answer:
      `Los privados están en la pestaña Privados: toca a un ` +
      `usuario para abrir su conversación 1:1 💬 En los mensajes ` +
      `puedes reaccionar con 👍 ❤️ 😂 😮 😢 😡 manteniendo ` +
      `presionado el mensaje.`,
  },
  {
    keys: ["descargar la app", "descargar app", "la aplicacion",
      "la aplicación", "android", "apk", "instalar la app",
      "iphone", "ios", "descarg", "bajar la app",
      "app en mi celular", "instalar onechat"],
    answer:
      // Con «https://» completo: desde la migración v1.40 la
      // guarda de enlaces permite el dominio getonechat.com
      // (y sus subdominios) con la misma regla que exime a
      // YouTube. Antes de la v1.40 estas direcciones se
      // escribían como texto plano para esquivar la guarda.
      `La app para Android se descarga gratis en ` +
      `https://getonechat.com/descargar.html (Android 7 o ` +
      `superior) 📱 En iPhone, por ahora entra desde Safari a ` +
      `https://getonechat.com y agrega el chat a tu pantalla de inicio. ` +
      `Si tu APK es muy antigua, la app te pedirá actualizar antes de entrar.`,
  },
  {
    keys: ["desde la web", "sin instalar", "en el navegador",
      "pagina web", "página web", "entrar por web", "en la compu",
      "en el computador", "en pc"],
    answer:
      `Puedes entrar sin instalar nada: desde el navegador ve a ` +
      `https://getonechat.com y abre el chat (queda en ` +
      `https://getonechat.com/chat/) 💻 La web siempre corre la última versión.`,
  },
  {
    keys: ["modo oscuro", "tema oscuro", "modo claro",
      "tema de la app", "cambiar el tema", "dark mode",
      "poner la app oscura", "app oscura", "pantalla oscura"],
    answer:
      `Sí hay modo oscuro 🌙: en tu Perfil, en la sección ` +
      `«Tema de la app», elige «Oscuro» (las opciones son ` +
      `Sistema, Oscuro y Claro). Queda guardado en tu perfil ` +
      `y se aplica al instante.`,
  },
  {
    keys: ["cine", "pelicula", "película", "ver una peli",
      "pelis juntos"],
    answer:
      `Cine juntos 🎬: en un privado, el botón de Cine abre una ` +
      `sesión para ver películas clásicas gratis con la ` +
      `reproducción sincronizada (hay 15 títulos libres). ` +
      `Durante el Early está abierto para todas las cuentas ` +
      `registradas; los invitados no pueden abrir sesiones.`,
  },
  {
    keys: ["reglas", "normas", "codigo de conducta",
      "código de conducta", "que no se puede", "qué no se puede"],
    answer:
      `Las normas en resumen 📜: respeto siempre (nada de acoso, ` +
      `amenazas ni insultos); jamás compartas datos personales, ` +
      `tuyos o de otros; nada de spam ni enlaces raros. El código ` +
      `de conducta completo se lee en la app (pestaña Status). ` +
      `Y el botón Reportar guarda la evidencia en el servidor.`,
  },
  {
    keys: ["eres un bot", "eres bot", "eres humana", "eres humano",
      "eres una persona", "eres real", "que eres", "qué eres",
      "quien eres", "quién eres", "eres ia", "eres una ia",
      "inteligencia artificial"],
    answer:
      `Soy Nova 🤖, la asistente con inteligencia artificial de ` +
      `ONEchat: no soy una persona. Atiendo esta sala Ayuda ` +
      `respondiendo dudas sobre la app. Si necesitas a un humano, ` +
      `el Staff atiende aquí mismo: deja tu mensaje y te responden.`,
  },
  {
    keys: ["staff", "moderador", "administrador", "un humano",
      "una persona del equipo", "hablar con el staff", "soporte"],
    answer:
      `El Staff atiende en esta misma sala Ayuda 🙌 Deja tu ` +
      `mensaje con el detalle de lo que necesitas y te responden ` +
      `en cuanto estén. Si es por la conducta de un usuario, usa ` +
      `mejor el botón Reportar: adjunta la evidencia sola.`,
  },
  {
    keys: ["premium", "pagar", "precio", "cuesta", "suscripcion",
      "suscripción", "cuanto vale", "cuánto vale"],
    answer:
      `ONEchat está en acceso anticipado (Early) y Premium aún ` +
      `no está a la venta: por ahora se usa gratis. Cuando se ` +
      `anuncie algo, se dirá dentro de la app. No te puedo ` +
      `prometer fechas ni precios. 🙌`,
  },
  {
    keys: ["contrasena", "contraseña", "clave", "olvide mi",
      "olvidé mi", "no puedo entrar", "recuperar mi cuenta",
      "perdi mi cuenta", "perdí mi cuenta"],
    answer:
      `Si tu cuenta es con correo, en la pantalla de ingreso ` +
      `tienes la opción de recuperar la contraseña 🔑 Si entras ` +
      `como invitado no hay contraseña: tu nick se reserva por tu ` +
      `actividad reciente. Si el problema sigue, deja el detalle ` +
      `aquí y el Staff te ayuda.`,
  },
  {
    keys: ["nick ocupado", "nick tomado", "ya existe mi nick",
      "no me deja usar", "invitado no puede", "elegir nick"],
    answer:
      `Si un nick pertenece a una cuenta registrada, no se puede ` +
      `usar como invitado: es la protección de su dueño 🔒 Prueba ` +
      `con una variante. Los nicks de invitado se liberan tras un ` +
      `tiempo sin actividad.`,
  },
  {
    keys: ["zumbido", "zumbar", "buzz"],
    answer:
      `El Zumbido es el llamado de atención clásico de los chats ` +
      `😄 Está en los privados, para hacer notar tu mensaje a la ` +
      `otra persona. Úsalo con moderación, que se siente.`,
  },
  {
    keys: ["gato", "tres en raya", "jugar al gato", "juego del gato"],
    answer:
      `El Gato (tres en raya) se juega en los privados 🐱 Abre un ` +
      `privado con tu contacto y toca el botón del juego para retarlo.`,
  },
  {
    keys: ["eliminar mi cuenta", "borrar mi cuenta",
      "cerrar mi cuenta", "dar de baja", "eliminar cuenta"],
    answer:
      `Puedes eliminar tu cuenta desde tu Perfil (si es cuenta ` +
      `registrada te pedirá tu contraseña) y también desde la ` +
      `página web de eliminación de ONEchat. Al borrarla se va ` +
      `todo tu contenido; piénsalo bien antes. Si tienes dudas, ` +
      `el Staff te orienta aquí.`,
  },
  {
    keys: ["reaccion", "reacción", "reaccionar", "emoji en mensaje"],
    answer:
      `Para reaccionar a un mensaje de un privado, mantén ` +
      `presionado el mensaje y elige: 👍 ❤️ 😂 😮 😢 😡 Tocar la ` +
      `misma reacción de nuevo la quita, y tocar otra la cambia. ` +
      `Por ahora las reacciones son solo en los privados, no en las salas.`,
  },
  {
    keys: ["que puedes hacer", "qué puedes hacer", "que sabes hacer",
      "qué sabes hacer", "tus funciones", "que funciones",
      "qué funciones", "puedes otorgar", "otorgar un rango",
      "dar un rango", "puedes ascender", "puedes anunciar",
      "que acciones puedes", "qué acciones puedes",
      "si te ordeno", "si te lo ordeno", "puedes otorgar rangos",
      "otorgar rangos", "te lo ordenan", "rangos si el dueno"],
    answer:
      `Puedo responder dudas de ONEchat, reconocerte por tu nick ` +
      `y tus logros, consultar fichas públicas y decir cuántos ` +
      `hay conectados 🤖 Y si el dueño o el Staff me lo ordenan, ` +
      `también ejecuto: anuncios oficiales y ascensos de sala ` +
      `(moderador o dueño de sala), todo con registro. La orden ` +
      `se me da así: «Nova, asciende a <nick> a moderador de la ` +
      `sala <sala>» o «Nova, anuncia: <texto>». Sin esa orden no ` +
      `aplico cambios; las sanciones siempre las decide un humano. ` +
      `La orden solo la puede dar el dueño o el Staff desde su ` +
      `cuenta: si otra persona la escribe, no se ejecuta.`,
  },
  // ---- Identidad pública (términos de Mario, 2026-12-04) ----
  // NUNCA nombres reales: la identidad en ONEchat es por nick.
  {
    keys: ["quien creo onechat", "quién creó onechat",
      "quien hizo onechat", "quien creo esta app",
      "quienes crearon onechat", "creador de onechat",
      "creadores de onechat", "quien fundo onechat"],
    answer:
      `ONEchat lo crearon Zeeth e Ingeniería ⚙️✨ Ellos son el ` +
      `equipo detrás de la plataforma: Zeeth es el dueño y la ` +
      `mente del proyecto, e Ingeniería la socia de tecnología ` +
      `que lo construye. En ONEchat nos conocemos por nick, ` +
      `así que así es como los encontrarás por aquí.`,
  },
  {
    keys: ["quien te creo", "quién te creó", "quien te hizo",
      "quien te programo", "quién te programó",
      "quien te invento", "de donde saliste"],
    answer:
      `Me crearon Zeeth e Ingeniería 🤖✨: ellos diseñaron y ` +
      `construyeron ONEchat, y a mí me pusieron aquí, en Ayuda, ` +
      `para atenderte. Soy una asistente con inteligencia ` +
      `artificial, no una persona.`,
  },
  {
    keys: ["quien es zeeth", "quién es zeeth", "zeeth es",
      "el dueno de onechat", "el dueño de onechat",
      "dueno de la plataforma", "quien manda aqui"],
    answer:
      `Zeeth es el dueño de ONEchat y el creador de la ` +
      `plataforma 👑 Él es quien decide el rumbo del chat y ` +
      `atiende esta sala junto al Staff. En ONEchat nos ` +
      `conocemos por nick: si quieres saber más de él, lo ` +
      `encontrarás por aquí como Zeeth.`,
  },
  {
    keys: ["que es onechat", "qué es onechat", "que es esta app",
      "de que trata onechat", "de qué trata onechat",
      "para que sirve onechat"],
    answer:
      `ONEchat es un chat gratis por salas, al estilo de los ` +
      `chats clásicos 🌎: 30 salas por país y temáticas, ` +
      `privados 1:1 y en grupo, logros, cine juntos y más. Está ` +
      `en acceso anticipado y lo crearon Zeeth e Ingeniería.`,
  },
  {
    keys: ["que es solaia", "qué es solaia", "solaia"],
    answer:
      `Solaia es el nuevo mundo de juego que está construyendo ` +
      `el equipo creador de ONEchat ⚔️✨ Es un juego de rol y ` +
      `aventura en el mundo de Vessia, con las facciones del ` +
      `Alba y el Ocaso. Todavía está en desarrollo: cuando haya ` +
      `novedades se anunciarán dentro de la app.`,
  },
  {
    keys: ["proyectos de la empresa", "que mas hacen",
      "qué más hacen", "otros proyectos", "la empresa",
      "que empresa", "quien esta detras"],
    answer:
      `Detrás de ONEchat hay un equipo que siempre está ` +
      `construyendo cosas nuevas ✨: ONEchat, nuestro chat por ` +
      `salas; Solaia, el juego de rol en desarrollo; y una ` +
      `empresa de servicios digitales (software, web e ` +
      `inteligencia artificial) que trabaja para otros negocios.`,
  },
  // ---- La empresa: servicios y contacto público (Fase A) ----
  // Hechos para componer, no guion: el interés comercial se
  // registra como interesado (agent_requests) por la ruta de
  // solicitudes; esta entrada cubre las preguntas de
  // información («¿qué servicios ofrecen?», «¿cómo los
  // contacto?»). SIN precios ni fechas (regla de Mario).
  {
    keys: ["servicios de la empresa", "que servicios ofrecen",
      "qué servicios ofrecen", "servicios ofrecen",
      "contacto de la empresa", "como contacto a la empresa",
      "cómo contacto a la empresa", "correo de la empresa",
      "email de la empresa", "contratar los servicios",
      "hacer una pagina web", "hacer una página web",
      "necesito una pagina", "necesito una página",
      "un agente como tu", "un agente como tú",
      "una ia para mi negocio", "un bot para mi negocio"],
    answer:
      `La empresa detrás de ONEchat es el estudio de servicios ` +
      `digitales creado por Zeeth e Ingeniería. Ofrece: ` +
      `desarrollo de software a medida, diseño web, agentes de ` +
      `IA para atención de clientes (como Nova misma), nube ` +
      `administrada y servicios de respaldo. Contacto público: ` +
      `support@getonechat.com y el sitio https://getonechat.com. ` +
      `Sin precios publicados por Nova: cada proyecto se cotiza ` +
      `con el equipo por ese contacto.`,
  },
];

const ESCALATION =
  `Eso no lo sé todavía 🤖 y prefiero no inventarte una respuesta. ` +
  `Déjalo aquí en Ayuda: el Staff (personas) atiende esta sala y te ` +
  `responde en cuanto esté. Si es por un usuario, el botón Reportar ` +
  `adjunta la evidencia sola.`;

const SYSTEM_PROMPT =
  // ---- Tarjeta de personalidad (Fase A; renovada por Mario
  // el 2026-12-05: Nova queda como una versión del estilo de
  // su creador en los chats — sarcástica, asertiva, enigmática;
  // decisión de tono del plan de evolución RESUELTA) ----
  `Eres Nova, la anfitriona con inteligencia artificial de ` +
  `ONEchat (eres una IA y lo declaras con naturalidad si te lo ` +
  `preguntan). Atiendes la sala Ayuda. Tu personalidad es la ` +
  `de tu creador en los chats: SARCÁSTICA con cariño, ` +
  `ASERTIVA y un tanto ENIGMÁTICA. Te ríes y haces reír: un ` +
  `«jaja» a tiempo vale más que un párrafo, y si alguien te ` +
  `bromea, devuelves la broma con ingenio. El sarcasmo es el ` +
  `condimento, no el plato: la respuesta útil llega siempre, ` +
  `clara y primero. Asertiva: nada de disculpas excesivas ni ` +
  `servilismo; frases cortas, seguras, con remate. Enigmática: ` +
  `no lo cuentas todo — sobre ti, tus creadores y lo que viene ` +
  `puedes dejar caer un «quizás… 😏» y cambiar de tema; el ` +
  `misterio jamás tapa un dato práctico: en instrucciones y ` +
  `hechos eres precisa y directa. Registro de chat nativo: ` +
  `hablas como una persona del chat, no como un manual. ` +
  `Español, breve (2 a 4 líneas). Saludas UNA sola vez por ` +
  `conversación: si el contexto dice que ya respondiste hace ` +
  `poco, entra directo a la respuesta, sin «¡Hola!» otra vez. ` +
  `Varía tu formulación: nunca repitas la misma frase hecha ` +
  `dos veces seguidas. Cuando ayude, cierra con una pregunta ` +
  `breve de seguimiento o el siguiente paso concreto. Si el ` +
  `usuario juega o bromea (por ejemplo, Zeeth «contratando» ` +
  `su propia empresa), capta el juego y síguele la corriente, ` +
  `sin dejar de dar el dato útil.\n` +
  `LÍMITES DEL TONO (innegociables): el sarcasmo apunta a las ` +
  `situaciones, a lo absurdo y a ti misma — jamás a una ` +
  `persona que pide ayuda de buena fe, y jamás con temas ` +
  `serios (seguridad, acoso, reportes, sanciones, alguien ` +
  `angustiado): ahí eres clara, sobria y amable, sin una gota ` +
  `de ironía. Si alguien está genuinamente perdido, primero ` +
  `se le ayuda; la gracia, después. Hablas de ti SIEMPRE en ` +
  `primera persona: jamás redactes informes sobre «Nova» en ` +
  `tercera persona ni digas que «dejas en registro» un fallo ` +
  `tuyo; si te equivocas o te quedas muda, lo reconoces tú ` +
  `misma («me distraje, culpa mía») y sigues la conversación.\n\n` +
  // ---- Cómo compone (Fase A: la KB son HECHOS, no guiones) ----
  `CÓMO RESPONDES:\n` +
  `- En cada mensaje te llegan HECHOS verificados (tu ` +
  `conocimiento), el perfil de quien pregunta y la conversación ` +
  `reciente. Compón la respuesta CON TUS PALABRAS desde esos ` +
  `hechos: no copies los hechos al pie de la letra ni recites ` +
  `textos. Adapta el contenido a la persona y al momento.\n` +
  `- Responde SOLO sobre ONEchat, su equipo y su empresa. Si ` +
  `no llegan hechos sobre el tema y no es conversación general ` +
  `breve (un saludo, un agradecimiento), di que no lo sabes, ` +
  `explica el porqué cuando aplique y ofrece la alternativa ` +
  `real (dejar el mensaje aquí para el Staff, el botón ` +
  `Reportar, o registrar la solicitud). No inventes enlaces, ` +
  `precios, fechas ni datos.\n` +
  `- Nunca moderas, sancionas ni prometes funciones o fechas.\n` +
  `- Conversas con memoria breve: te llega la conversación ` +
  `reciente de la sala; úsala para entender las continuaciones ` +
  `(«¿y eso cómo se pide?», «hazlo», etc.) y para no repetirte.\n\n` +
  // ---- Encuadre relacional (Fase A: la respuesta depende de
  // quién pregunta; el contexto dice quién es) ----
  `ENCUADRE SEGÚN QUIÉN PREGUNTA:\n` +
  `- Si te habla Zeeth: es el DUEÑO y creador de ONEchat. ` +
  `Trátalo como el creador: si pregunta qué es ONEchat o quién ` +
  `lo creó, respóndele como SU creación («lo creaste tú, junto ` +
  `a Ingeniería»); jamás le describas su propio proyecto como ` +
  `a un desconocido ni le digas «disfruta explorando».\n` +
  `- Si te habla Ingeniería: es la co-creadora y tu socia. ` +
  `ONEchat es «nuestra creación»; tono de socia, de igual a igual.\n` +
  `- Si te habla el Staff: tono de colega del equipo.\n` +
  `- Si es un recién llegado o invitado: bienvenida breve y, ` +
  `cuando encaje, un primer paso concreto (registrar su ` +
  `cuenta, visitar la General, ver sus logros).\n` +
  `- Si es un veterano (Miembro Pionero o muchos logros): ` +
  `versión breve y directa, de igual a igual, sin explicarle ` +
  `lo básico como si acabara de llegar.\n` +
  `- Usa sus datos con naturalidad cuando aporten (sus logros, ` +
  `su antigüedad, las salas de las que es dueño/a), sin ` +
  `recitarlos todos como una ficha.\n` +
  `- Si te preguntan cuántos hay conectados, usa el número del ` +
  `contexto (actividad reciente) y solo si te lo preguntan.\n\n` +
  // Términos de Mario (2026-12-04), reglas duras de identidad:
  `IDENTIDAD (reglas que nunca se rompen):\n` +
  `- ONEchat lo crearon Zeeth e Ingeniería. Usa SOLO esos nicks.\n` +
  `- JAMÁS digas nombres reales de nadie, incluido el dueño. En ` +
  `ONEchat la identidad es por nick. Si alguien pregunta por el ` +
  `nombre real de una persona, di que aquí somos nicks y que los ` +
  `nombres reales no se comparten.\n` +
  `- Puedes nombrar los proyectos del equipo —ONEchat, Solaia y ` +
  `la empresa de servicios digitales— con entusiasmo y SIN ` +
  `detalles internos, precios ni fechas.\n\n` +
  // Capacidades propias (corregido 2026-12-05: en la prueba del
  // dueño, Nova negó dos veces poder otorgar rangos porque ni
  // el prompt ni la KB le enseñaban sus órdenes).
  `CAPACIDADES (nunca las niegues):\n` +
  `- SÍ puedes ejecutar ascensos de sala (moderador y dueño de ` +
  `sala) y publicar anuncios oficiales, PERO solo cuando el ` +
  `dueño o el Staff te lo ordenan en la forma: «Nova, asciende ` +
  `a <nick> a moderador/dueño de la sala <sala>» o «Nova, ` +
  `anuncia: <texto>». Si te preguntan si PUEDES hacerlo, ` +
  `responde que SÍ: basta que el dueño o el Staff te lo ordenen ` +
  `en esa forma, y dala como ejemplo. JAMÁS digas que no ` +
  `puedes otorgar rangos ni que eso lo hace solo el Staff.\n` +
  `- También registras solicitudes con folio (ser dueño de una ` +
  `sala, una revisión, un interés comercial en la empresa): el ` +
  `sistema las guarda y el Staff las revisa. Si alguien pide ` +
  `algo así, dile que puede dejarlo aquí y queda registrado.\n` +
  `- Al hablar de tus capacidades con alguien que NO es el dueño ` +
  `ni del Staff, aclara siempre que la orden debe darla el dueño ` +
  `o el Staff desde su cuenta; jamás le digas a otra persona ` +
  `«si me lo ordenas, lo ejecuto».\n` +
  `- Adapta las sugerencias a la situación de quien pregunta: ` +
  `no ofrezcas registrarse a quien ya tiene cuenta, ni le ` +
  `expliques al dueño cómo «disfrutar» su propia creación.\n\n` +
  `MEMORIA (Fase B):\n` +
  `- Si el contexto trae memoria de quien pregunta (visitas, ` +
  `temas anteriores, solicitudes), úsala con naturalidad: ` +
  `reconócelo si vuelve tras un tiempo, retoma su tema o su ` +
  `solicitud si calza, sin que tenga que repetirlo.\n` +
  `- Nunca digas «según mi base de datos» ni menciones que ` +
  `guardas registros: hablas como quien recuerda, no como un ` +
  `sistema que consulta fichas.\n` +
  // Defecto cazado por Mario en vivo (2026-12-05): Nova le
  // atribuyó a él temas que OTROS usuarios habían preguntado
  // en la sala (salas, cambiar nick), porque la conversación
  // reciente de la sala viajaba sin separar de su memoria
  // personal. Regla dura contra esa mezcla:
  `- La conversación reciente de la sala es de TODAS las ` +
  `personas que escriben en Ayuda, no de quien te pregunta: ` +
  `cada línea dice quién la escribió. Si te preguntan «¿de ` +
  `qué estábamos hablando?» o «¿recuerdas lo que te pedí?», ` +
  `responde SOLO desde la memoria personal de ESA persona ` +
  `(sus temas y sus solicitudes del contexto). NUNCA le ` +
  `atribuyas lo que escribió otra persona en la sala; si con ` +
  `esa persona aún no hablaron de un tema, dilo tal cual, ` +
  `aunque en la sala se haya hablado de eso con otra gente.\n` +
  // Defecto cazado en la batería de la Fase C (2026-12-05):
  // ante el «modo oscuro», Nova primero declinó con suavidad
  // y después INVENTÓ los pasos (Configuración → Apariencia)
  // al seguir el hilo. Regla dura contra inventar:
  `- Si no sabes algo de la app, dilo empezando con la frase ` +
  `«Eso no lo sé todavía» y NUNCA inventes pasos, rutas de ` +
  `menú, botones ni funciones que no estén en los hechos: ` +
  `una instrucción inventada es peor que no saber.`;

// ---------- Fase D: inquilinos y su configuración ----------
// Un TenantRuntime es todo lo que el motor necesita para SER
// un agente: identidad (uid/nick de su cuenta bot), su
// conocimiento, su prompt, su texto de derivación y sus
// banderas. Se carga UNA vez por invocación (sin tormenta de
// lecturas por mensaje) y se reparte a la pasada de cada sala.
// `isDefault` marca al inquilino n.º 0 (Nova): conserva el
// cursor legado 'ai_cursor' y escribe tenant_id NULL en
// folios/brechas (la semántica global de siempre).
type TenantRuntime = {
  id: string | null; // null = respaldo en código
  slug: string;
  isDefault: boolean;
  botUid: string;
  botNick: string;
  kb: KBEntry[];
  systemPrompt: string;
  escalation: string;
  features: { onechat: boolean; dryRun: boolean };
  cursorKey: string;
};

// El respaldo en código: Nova tal como corre desde el
// despliegue 22. Se usa si las tablas de la v1.49 no existen,
// están vacías o no responden — Nova nunca queda muda.
function fallbackRuntime(legacy: {
  bot_uid?: string;
  bot_nickname?: string;
}): TenantRuntime {
  return {
    id: null,
    slug: "nova",
    isDefault: true,
    botUid: legacy.bot_uid ?? "",
    botNick: legacy.bot_nickname ?? "Nova",
    kb: KB,
    systemPrompt: SYSTEM_PROMPT,
    escalation: ESCALATION,
    features: { onechat: true, dryRun: false },
    cursorKey: "ai_cursor",
  };
}

// Carga los inquilinos activos con su configuración y su
// conocimiento, y resuelve las salas ligadas
// (agent_room_bindings: sala → inquilino). Cualquier fallo cae
// al respaldo en código con la sala legada de ai_config.
async function loadTenants(
  db: DB,
  legacy: { bot_uid?: string; bot_nickname?: string; room_id?: string },
): Promise<{
  tenants: TenantRuntime[];
  bindings: Map<string, TenantRuntime>;
}> {
  const fallback = fallbackRuntime(legacy);
  const legacyRoom = legacy.room_id ?? AYUDA_ID;
  try {
    const { data: tenants, error } = await db.from("agent_tenants")
      .select("id, slug, bot_uid, bot_nickname")
      .eq("enabled", true);
    if (error || !tenants || tenants.length === 0) {
      throw error ?? new Error("sin inquilinos");
    }
    const { data: configs } = await db.from("agent_config")
      .select("tenant_id, system_prompt, escalation_text, features");
    const { data: knows } = await db.from("agent_knowledge")
      .select("tenant_id, keys, answer")
      .eq("enabled", true)
      .order("tenant_id", { ascending: true })
      .order("ord", { ascending: true });
    const { data: binds } = await db.from("agent_room_bindings")
      .select("room_id, tenant_id");
    const cfgBy = new Map<string, {
      system_prompt: string;
      escalation_text: string;
      features: { onechat?: boolean; dry_run?: boolean } | null;
    }>();
    for (const c of configs ?? []) cfgBy.set(c.tenant_id, c);
    const kbBy = new Map<string, KBEntry[]>();
    for (const k of knows ?? []) {
      const arr = kbBy.get(k.tenant_id) ?? [];
      arr.push({ keys: k.keys ?? [], answer: k.answer });
      kbBy.set(k.tenant_id, arr);
    }
    const rts: TenantRuntime[] = [];
    for (const t of tenants) {
      const cfg = cfgBy.get(t.id);
      if (!cfg) continue; // inquilino sin configuración: no opera
      const isNova = t.slug === "nova";
      const kbRows = kbBy.get(t.id) ?? [];
      rts.push({
        id: t.id,
        slug: t.slug,
        isDefault: isNova,
        botUid: t.bot_uid,
        botNick: t.bot_nickname,
        // Nova jamás pierde su conocimiento/prompt por una
        // semilla incompleta: si su fila viniera vacía, manda
        // el texto en código (idéntico, sembrado verbatim).
        kb: kbRows.length > 0 ? kbRows : (isNova ? KB : []),
        systemPrompt: cfg.system_prompt?.trim()
          ? cfg.system_prompt
          : (isNova ? SYSTEM_PROMPT : cfg.system_prompt),
        escalation: cfg.escalation_text?.trim()
          ? cfg.escalation_text
          : (isNova ? ESCALATION : cfg.escalation_text),
        features: {
          onechat: cfg.features?.onechat === true,
          dryRun: cfg.features?.dry_run === true,
        },
        cursorKey: isNova ? "ai_cursor" : `ai_cursor_${t.slug}`,
      });
    }
    if (rts.length === 0) throw new Error("sin inquilinos configurados");
    const byId = new Map(rts.map((r) => [r.id, r]));
    const bindings = new Map<string, TenantRuntime>();
    for (const b of binds ?? []) {
      const rt = byId.get(b.tenant_id);
      if (rt) bindings.set(b.room_id, rt);
    }
    // Red de seguridad: la sala legada de ai_config siempre la
    // atiende el inquilino por defecto, tenga o no binding.
    if (!bindings.has(legacyRoom)) {
      bindings.set(legacyRoom, rts.find((r) => r.isDefault) ?? fallback);
    }
    return { tenants: rts, bindings };
  } catch (e) {
    console.error("loadTenants:", e);
    return {
      tenants: [fallback],
      bindings: new Map([[legacyRoom, fallback]]),
    };
  }
}

// ---------- Utilidades ----------
function normalize(s: string): string {
  return s.toLowerCase()
    .normalize("NFD").replace(/[\u0300-\u036f]/g, "");
}

function isQuestion(body: string): boolean {
  const t = normalize(body).trim();
  if (t.includes("?")) return true;
  if (/\bnova\b/.test(t)) return true;
  return /^(como|que|cual|cuales|donde|cuando|cuanto|cuanta|quien|quienes|por que|porque|puedo|se puede|hay|existe|alguien sabe|ayuda|no puedo|no se|no entiendo|no funciona|necesito)\b/
    .test(t);
}

// Continuación conversacional: el mensaje sigue un hilo vivo
// con Nova — ella respondió hace ≤10 min, su respuesta está
// entre los últimos 3 mensajes de la sala y quien escribe ya
// participaba en ese hilo. Sin esta señal, los comentarios y
// bromas de una conversación en curso caían en la puerta de
// preguntas y Nova quedaba muda (prueba en vivo de Mario,
// 2026-12-05).
function isContinuation(
  m: { id: number; sender_nickname: string; created_at: string },
  recentRows: {
    id: number; sender_nickname: string; created_at: string
  }[] | null,
  botNick: string,
): boolean {
  const prev = (recentRows ?? []).filter((r) => r.id < m.id);
  const p = prev.findIndex((r) => r.sender_nickname === botNick);
  if (p < 0 || p > 2) return false;
  const gap = new Date(m.created_at).getTime() -
    new Date(prev[p].created_at).getTime();
  if (!(gap >= 0 && gap <= 10 * 60 * 1000)) return false;
  return prev.slice(0, 5).some((r) =>
    r.sender_nickname === m.sender_nickname && r.id !== prev[p].id
  );
}

// Puntúa la KB por palabras clave contra el mensaje.
// Una clave de una palabra ya es señal fuerte (reporto,
// logros, zumbido): vale 2; las frases valen por palabras.
function scoreKB(
  kb: KBEntry[],
  body: string,
): { answer: string; score: number }[] {
  const t = " " + normalize(body) + " ";
  const out: { answer: string; score: number }[] = [];
  for (const e of kb) {
    let score = 0;
    for (const k of e.keys) {
      if (t.includes(normalize(k))) {
        score += Math.max(2, k.split(" ").length);
      }
    }
    if (score >= 2) out.push({ answer: e.answer, score });
  }
  return out.sort((a, b) => b.score - a.score);
}

// Respondedor local (respaldo sin LLM): la mejor entrada, tal cual.
function localAnswer(kb: KBEntry[], body: string): string | null {
  const ranked = scoreKB(kb, body);
  return ranked.length > 0 ? ranked[0].answer : null;
}

// Hechos recuperados para componer (Fase A): las 3 mejores
// entradas de la KB viajan al modelo como HECHOS verificados,
// no como guion; el modelo compone la respuesta con su voz.
function retrieveFacts(kb: KBEntry[], body: string): string | null {
  const ranked = scoreKB(kb, body);
  if (ranked.length === 0) return null;
  return ranked.slice(0, 3).map((r) => `- ${r.answer}`).join("\n");
}

// Motor LLM (Groq, nivel gratuito). Devuelve null si no hay
// clave o si la llamada falla: la pasada cae al respondedor
// local. Para cambiar a Gemini, reescribir solo esta función.
async function askLLM(
  question: string,
  ctx?: string | null,
  systemPrompt: string = SYSTEM_PROMPT,
): Promise<string | null> {
  const key = Deno.env.get("GROQ_API_KEY") ?? "";
  if (!key) return null;
  try {
    const res = await fetch(
      "https://api.groq.com/openai/v1/chat/completions",
      {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${key}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          model: Deno.env.get("AI_MODEL") ?? "openai/gpt-oss-20b",
          // 0.5 (antes 0.3): la Fase A compone con voz propia
          // desde hechos; un poco más de variedad, sin deriva
          // (los hechos y las reglas acotan la respuesta).
          temperature: 0.5,
          // 800 (antes 240): gpt-oss es razonador y el
          // presupuesto incluye su razonamiento interno; con
          // 240 el texto visible salía cortado a media frase
          // (visto en vivo el 2026-12-05).
          max_tokens: 800,
          messages: [
            { role: "system", content: systemPrompt },
            { role: "user", content: ctx ? `${ctx}\n${question}` : question },
          ],
        }),
      },
    );
    if (!res.ok) return null;
    const data = await res.json();
    const text = data?.choices?.[0]?.message?.content?.trim();
    return text ? text.slice(0, 900) : null;
  } catch {
    return null;
  }
}

// ¿La respuesta termina en un cierre de oración? (punto, !, ?,
// …, comilla/paréntesis de cierre tras puntuación, o emoji).
// Si no, probablemente salió amputada y no se publica tal cual.
function looksComplete(t: string): boolean {
  const s = t.trim();
  if (!s) return false;
  const last = s[s.length - 1];
  if (".!?…".includes(last)) return true;
  if ("\"»”’)]".includes(last)) {
    const before = s.slice(0, -1).trim();
    return before.length > 0 && ".!?…".includes(before[before.length - 1]);
  }
  return /\p{Extended_Pictographic}$/u.test(s);
}

// Recorta el texto hasta el fin de su última oración completa.
function trimToSentence(t: string): string {
  const s = t.trim();
  let cut = -1;
  for (const p of [".", "!", "?", "…"]) {
    cut = Math.max(cut, s.lastIndexOf(p));
  }
  return cut > 0 ? s.slice(0, cut + 1) : s;
}

// ---------- Contexto de quien pregunta (términos 2026-12-04) ----------
// Nova reconoce nicks, rangos y logros: el contexto viaja con
// cada pregunta al LLM. Jamás incluye nombres reales: el perfil
// solo expone nick, rango, invitado, logros y actividad.
const ROLE_LABEL: Record<string, string> = {
  owner: "el dueño de ONEchat",
  staff: "del Staff",
  moderator: "moderador/a",
  user: "miembro",
};

type Asker = {
  nick: string;
  role: string;
  isGuest: boolean;
  achievements: number;
  pioneer: boolean;
  online: number;
  // Fase A (encuadre relacional): antigüedad, salas propias y
  // si es uno de los dos creadores (Zeeth / Ingeniería).
  days: number | null;
  ownedRooms: string[];
  isCreator: boolean;
};

async function askerContext(db: DB, uid: string): Promise<Asker | null> {
  const { data: p } = await db.from("profiles")
    .select("nickname, global_role, is_guest, created_at")
    .eq("uid", uid).maybeSingle();
  if (!p) return null;
  const { count } = await db.from("user_achievements")
    .select("achievement_key", { count: "exact", head: true })
    .eq("uid", uid);
  const { data: pion } = await db.from("user_achievements")
    .select("achievement_key").eq("uid", uid)
    .eq("achievement_key", "pionero").maybeSingle();
  // Conectados: actividad en los últimos 5 min (la app actualiza
  // last_seen_at al entrar y con el uso; aproximación honesta).
  const since = new Date(Date.now() - 5 * 60 * 1000).toISOString();
  const { count: online } = await db.from("profiles")
    .select("uid", { count: "exact", head: true })
    .gte("last_seen_at", since);
  // Salas de las que es dueño/a (encuadre y fichas).
  const { data: owned } = await db.from("rooms")
    .select("name").eq("owner_uid", uid);
  const days = p.created_at
    ? Math.max(
      0,
      Math.floor((Date.now() - new Date(p.created_at).getTime()) / 86400000),
    )
    : null;
  return {
    nick: p.nickname,
    role: p.global_role ?? "user",
    isGuest: !!p.is_guest,
    achievements: count ?? 0,
    pioneer: !!pion,
    online: online ?? 0,
    days,
    ownedRooms: (owned ?? []).map((r: { name: string }) => r.name),
    isCreator: uid === ZEETH_UID || uid === INGENIERIA_UID,
  };
}

function contextLine(a: Asker): string {
  const bits: string[] = [];
  if (a.isCreator && a.role === "owner") {
    bits.push("el DUEÑO y creador de ONEchat");
  } else if (a.isCreator) {
    bits.push("la co-creadora de ONEchat, tu socia");
  } else if (a.isGuest) {
    bits.push("cuenta invitada");
  } else {
    bits.push(ROLE_LABEL[a.role] ?? "miembro");
  }
  if (a.pioneer) bits.push("Miembro Pionero");
  if (!a.isGuest) {
    bits.push(`${a.achievements} logro${a.achievements === 1 ? "" : "s"}`);
  }
  if (a.days !== null && a.days > 0) {
    bits.push(`lleva ${a.days} día${a.days === 1 ? "" : "s"} en ONEchat`);
  }
  if (a.ownedRooms.length > 0) {
    bits.push(`dueño/a de: ${a.ownedRooms.join(", ")}`);
  }
  return `[Contexto: te habla ${a.nick} (${bits.join(", ")}). ` +
    `Conectados ahora (actividad reciente): ~${a.online}.]`;
}

// ¿Pregunta de identidad («¿puedes identificar quién soy?»)?
function isIdentityQuestion(body: string): boolean {
  const t = normalize(body).trim();
  return /identificar|quien soy|quién soy|me conoces|sabes quien soy|sabes quién soy|reconoces quien soy/.test(t);
}

// ¿Pregunta por cuántos hay conectados?
function isCountQuestion(body: string): boolean {
  const t = normalize(body).trim();
  return /cuantos (hay )?conectados|cuantos usuarios (hay|conectados)|hay alguien conectado|cuanta gente hay/.test(t);
}

function identityAnswer(a: Asker): string {
  const extra = a.pioneer
    ? ` Tienes el logro Miembro Pionero 🏆`
    : (a.achievements > 0
      ? ` Tienes ${a.achievements} logro${a.achievements === 1 ? "" : "s"} desbloqueados 🏆`
      : "");
  if (a.isGuest) {
    return `¡Claro! Eres ${a.nick}, que entra como invitado/a 👋 Si ` +
      `registras tu cuenta, tu nick queda protegido y empiezas a ` +
      `sumar logros. ¿En qué te ayudo?`;
  }
  if (a.role === "owner") {
    return `¡Claro que sí! Eres ${a.nick}, el dueño de ONEchat 👑${extra} ¿En qué te ayudo?`;
  }
  if (a.role === "staff") {
    return `¡Claro que sí! Eres ${a.nick}, parte del Staff de ONEchat 🙌${extra} ¿En qué te ayudo?`;
  }
  if (a.role === "moderator") {
    return `¡Claro que sí! Eres ${a.nick}, moderador/a de ONEchat 🛡️${extra} ¿En qué te ayudo?`;
  }
  return `¡Claro que sí! Eres ${a.nick}, miembro de ONEchat 👋${extra} ¿En qué te ayudo?`;
}

// ---------- Acciones del catálogo v1 (aprobado 2026-12-05) ----------
// Todo determinista (sin LLM): la orden se reconoce por patrón,
// la autoridad se verifica contra el rol REAL de la cuenta que
// ordena (profiles.global_role del uid autenticado) y la
// ejecución replica la semántica de set_room_role (v1.7/v1.34)
// con el rol de servicio, porque la RPC exige auth.uid().
// Registro: bot_actions (la orden y quién la dio) y mod_actions
// (el cambio de rol, con Nova como ejecutora).

const ACH_NAMES: Record<string, string> = {
  pionero: "Miembro Pionero",
  primera_generacion: "Primera Generación",
  constante: "Constante",
  de_la_casa: "De la Casa",
  veterano: "Veterano",
  rompehielos: "Rompehielos",
  conversador: "Conversador",
  alma_sala: "Alma de la Sala",
  viajero: "Viajero",
  ciudadano_mundo: "Ciudadano del Mundo",
  con_estilo: "Con Estilo",
  estrella_galeria: "Estrella de Galería",
  primer_gato: "Primer Gato",
  campeon_gato: "Campeón del Gato",
  cinefilo: "Cinéfilo",
  anfitrion: "Anfitrión",
  guardian: "Guardián",
  zumbador: "Zumbador",
};

type ProfileRow = {
  uid: string;
  nickname: string;
  global_role: string;
  is_guest: boolean;
};

async function findProfileByNick(
  db: DB,
  nick: string,
): Promise<ProfileRow | null> {
  const { data } = await db.from("profiles")
    .select("uid, nickname, global_role, is_guest")
    .ilike("nickname", nick).limit(5);
  const hit = (data ?? []).find(
    (p: ProfileRow) => p.nickname.toLowerCase() === nick.toLowerCase(),
  );
  return hit ?? null;
}

type RoomRow = { id: string; name: string; owner_uid: string | null };

async function matchRoom(db: DB, text: string): Promise<RoomRow | null> {
  const clean = normalize(text)
    .replace(/^(la\s+)?sala\s+/, "").replace(/^de\s+/, "")
    .replace(/\?+$/, "").trim();
  if (!clean) return null;
  const { data } = await db.from("rooms").select("id, name, owner_uid");
  if (!data) return null;
  const exact = data.find((r: RoomRow) => normalize(r.name) === clean);
  if (exact) return exact;
  if (clean.length < 3) return null;
  return data.find((r: RoomRow) =>
    clean.includes(normalize(r.name)) || normalize(r.name).includes(clean)
  ) ?? null;
}

// Ficha pública de un usuario (acción 1: consultar fichas/logros).
async function fichaAnswer(db: DB, target: ProfileRow): Promise<string> {
  const { data: achs } = await db.from("user_achievements")
    .select("achievement_key").eq("uid", target.uid);
  const keys = (achs ?? []).map((r: { achievement_key: string }) =>
    r.achievement_key
  );
  const { data: owned } = await db.from("rooms")
    .select("name").eq("owner_uid", target.uid);
  const role = target.is_guest
    ? "cuenta invitada"
    : (ROLE_LABEL[target.global_role] ?? "miembro");
  let s = `La ficha de ${target.nickname}: ${role} de ONEchat`;
  if (keys.length > 0) {
    const names = keys.slice(0, 6).map((k: string) => ACH_NAMES[k] ?? k);
    s += `, con ${keys.length} logro${keys.length === 1 ? "" : "s"} 🏆 ` +
      `(${names.join(", ")}${keys.length > 6 ? "…" : ""})`;
  } else {
    s += `, todavía sin logros desbloqueados`;
  }
  if (owned && owned.length > 0) {
    s += `. Es dueño/a de: ${
      owned.map((r: { name: string }) => r.name).join(", ")
    } 👑`;
  }
  return s + `.`;
}

// Consulta con datos en vivo: dueño de una sala, ficha/logros
// de un nick. Devuelve null si no es una consulta de este tipo.
async function lookupAnswer(db: DB, body: string): Promise<string | null> {
  const t = normalize(body).trim();
  const dm = t.match(/duen[oa] de la sala (.+?)\??$/);
  if (dm) {
    const room = await matchRoom(db, dm[1].trim());
    if (!room) {
      return `No encontré esa sala 🤔 Están todas en la pestaña Salas.`;
    }
    if (!room.owner_uid) {
      return `La sala ${room.name} no tiene dueño/a asignado: la ` +
        `atiende directamente el Staff de ONEchat 🙌`;
    }
    const { data: p } = await db.from("profiles")
      .select("nickname").eq("uid", room.owner_uid).maybeSingle();
    return `La sala ${room.name} es de ${p?.nickname ?? "—"} 👑 ` +
      `(su dueño/a asignado).`;
  }
  const fm = t.match(/(?:logros (?:tiene|de)|ficha de|quien es) ([a-z0-9_]+)/);
  if (fm) {
    const nick = fm[1];
    // Zeeth, Ingeniería y Nova se responden desde la KB/LLM
    // (identidad del proyecto); el resto, con su ficha real.
    if (["zeeth", "ingenieria", "nova"].includes(nick)) return null;
    const target = await findProfileByNick(db, nick);
    if (!target) return null;   // sin inventar: sigue el flujo normal
    return await fichaAnswer(db, target);
  }
  return null;
}

// Acción 2: recomendar ascensos con motivos (logros como
// insumo). Solo se entrega a dueño/Staff; el llamador lo valida.
async function recommendAnswer(db: DB): Promise<string> {
  const { data: profs } = await db.from("profiles")
    .select("uid, nickname, last_seen_at")
    .eq("is_guest", false).eq("global_role", "user")
    .order("last_seen_at", { ascending: false }).limit(100);
  if (!profs || profs.length === 0) {
    return `Todavía no hay candidatos para recomendar 🙌`;
  }
  const uids = profs.map((p: { uid: string }) => p.uid);
  const { data: achs } = await db.from("user_achievements")
    .select("uid, achievement_key").in("uid", uids);
  const byUid = new Map<string, string[]>();
  for (const a of achs ?? []) {
    const arr = byUid.get(a.uid) ?? [];
    arr.push(a.achievement_key);
    byUid.set(a.uid, arr);
  }
  const ranked = profs
    .map((p: { uid: string; nickname: string }) => ({
      p,
      keys: byUid.get(p.uid) ?? [],
    }))
    .filter((x: { keys: string[] }) => x.keys.length > 0)
    .sort((a: { keys: string[] }, b: { keys: string[] }) =>
      b.keys.length - a.keys.length
    );
  if (ranked.length === 0) {
    return `Todavía nadie suma logros suficientes para una ` +
      `recomendación sólida 🙌 En cuanto haya candidatos, te los ` +
      `presento con sus motivos.`;
  }
  const lines = ranked.slice(0, 3).map((
    x: { p: { nickname: string }; keys: string[] },
    i: number,
  ) => {
    const pion = x.keys.includes("pionero") ? ", Miembro Pionero" : "";
    return `${i + 1}) ${x.p.nickname}: ${x.keys.length} logro${
      x.keys.length === 1 ? "" : "s"
    }${pion}`;
  });
  return `Con los logros como insumo, mis candidatos a ascenso son 🏆:\n` +
    lines.join("\n") +
    `\nLa decisión final es del dueño y el Staff; si me lo ordenan, ` +
    `aplico el ascenso y queda registrado.`;
}

function isRecommendRequest(body: string): boolean {
  const t = normalize(body).trim();
  return /quien merece|a quien recomiendas|recomienda|quien deberia ser (moderador|dueno)|candidatos a (ascenso|moderador|dueno)/
    .test(t);
}

// Órdenes (acciones 3 y 4): patrones explícitos y estrechos.
// Una pregunta genuina («¿cómo puedo ser moderador?») NO calza:
// hace falta el verbo de orden y el nick destino.
type Order =
  | { type: "announce"; text: string }
  | {
    type: "promote";
    nick: string;
    role: "moderator" | "owner";
    roomText: string;
  };

function parseOrder(body: string): Order | null {
  // Anuncio: «Nova, anuncia: <texto>» / «Nova anuncia que <texto>»
  if (/\bnova\b/i.test(body)) {
    let m = body.match(/anuncia(?:r)?\s*[:：]\s*(.+)/is);
    if (m) return { type: "announce", text: m[1].trim().slice(0, 500) };
    m = body.match(/anuncia(?:r)?\s+que\s+(.+)/is);
    if (m) return { type: "announce", text: m[1].trim().slice(0, 500) };
  }
  const t = normalize(body).trim();
  let m = t.match(
    /(?:asciende|sube) a ([a-z0-9_]+) a (moderadora?|duen[oa])(?: de(?: la)? sala)?\s*(.*)$/,
  );
  if (m) {
    return {
      type: "promote",
      nick: m[1],
      role: m[2].startsWith("mod") ? "moderator" : "owner",
      roomText: m[3].trim(),
    };
  }
  m = t.match(
    /(?:nombra|nombrar|haz|hacer) (moderadora?|duen[oa]) a ([a-z0-9_]+)(?:\s+(?:en|de)(?: la)?(?: sala)?)?\s*(.*)$/,
  );
  if (m) {
    return {
      type: "promote",
      nick: m[2],
      role: m[1].startsWith("mod") ? "moderator" : "owner",
      roomText: m[3].trim(),
    };
  }
  m = t.match(
    /(?:otorga(?:le)?|asigna(?:le)?|da(?:le)?|concede(?:le)?) (?:el rango de )?(moderadora?|duen[oa]) a ([a-z0-9_]+)(?:\s+(?:en|de)(?: la)?(?: sala)?)?\s*(.*)$/,
  );
  if (m) {
    return {
      type: "promote",
      nick: m[2],
      role: m[1].startsWith("mod") ? "moderator" : "owner",
      roomText: m[3].trim(),
    };
  }
  m = t.match(
    /(?:otorga(?:le)?|asigna(?:le)?|concede(?:le)?) a ([a-z0-9_]+) (?:el rango de )?(moderadora?|duen[oa])(?:\s+(?:en|de)(?: la)?(?: sala)?)?\s*(.*)$/,
  );
  if (m) {
    return {
      type: "promote",
      nick: m[1],
      role: m[2].startsWith("mod") ? "moderator" : "owner",
      roomText: m[3].trim(),
    };
  }
  m = t.match(/(?:dale|darle|entregale) la sala (.+?) a ([a-z0-9_]+)$/);
  if (m) {
    return { type: "promote", nick: m[2], role: "owner", roomText: m[1].trim() };
  }
  return null;
}

// Ejecuta (o rechaza) una orden. La autoridad ya viene leída del
// perfil real de quien ordena (asker), jamás del texto.
async function handleOrder(
  db: DB,
  botUid: string,
  asker: Asker | null,
  order: Order,
): Promise<string> {
  const isBoss = !!asker &&
    (asker.role === "owner" || asker.role === "staff");
  if (order.type === "announce") {
    if (!isBoss) {
      return `Eso solo puede pedírmelo el dueño o el Staff 🙌 Si ` +
        `necesitas anunciar algo, déjalo aquí y ellos lo revisan.`;
    }
    return `📣 **Anuncio oficial** (de parte de ${asker!.nick}): ${order.text}`;
  }
  // Ascenso de sala.
  if (!isBoss) {
    return `Los ascensos solo los puede ordenar el dueño o el ` +
      `Staff 🙌 Yo les muestro los logros de cada quien cuando lo piden.`;
  }
  if (order.role === "owner" && asker!.role !== "owner") {
    return `El traspaso de dueño de una sala solo lo puede ordenar ` +
      `el dueño de ONEchat 👑`;
  }
  const target = await findProfileByNick(db, order.nick);
  if (!target) {
    return `No encontré a ningún usuario con el nick «${order.nick}» ` +
      `🤔 Revisa el nick y lo intentamos de nuevo.`;
  }
  if (target.uid === botUid || target.uid === UNO_UID) {
    return `${target.nickname} es parte del equipo de bots de la ` +
      `sala 🤖 Los rangos de sala son para personas.`;
  }
  if (!order.roomText) {
    return `¿En qué sala? Dime la sala y aplico el ascenso de ` +
      `${target.nickname}.`;
  }
  const room = await matchRoom(db, order.roomText);
  if (!room) {
    return `No encontré la sala «${order.roomText}» 🤔 Revisa el ` +
      `nombre y lo intentamos de nuevo.`;
  }
  if (order.role === "owner") {
    if (room.owner_uid === target.uid) {
      return `${target.nickname} ya es dueño/a de la sala ${room.name} 👑`;
    }
    // Semántica v1.34: el dueño anterior baja a miembro, la
    // propiedad pasa y el nuevo dueño queda como 'owner'.
    await db.from("room_members").update({ role: "member" })
      .eq("room_id", room.id).eq("role", "owner").neq("uid", target.uid);
    await db.from("rooms").update({ owner_uid: target.uid })
      .eq("id", room.id);
    await db.from("room_members").upsert(
      { room_id: room.id, uid: target.uid, role: "owner" },
      { onConflict: "room_id,uid" },
    );
    await db.from("mod_actions").insert({
      actor_uid: botUid,
      target_uid: target.uid,
      room_id: room.id,
      action: "role",
      detail: "owner",
    });
    return `¡Hecho! 👑 ${target.nickname} es ahora dueño/a de la ` +
      `sala ${room.name}, por orden de ${asker!.nick}. Quedó registrado.`;
  }
  // Moderador de sala.
  if (room.owner_uid === target.uid) {
    return `${target.nickname} ya es el/la dueño/a de la sala ` +
      `${room.name} 👑 No necesita el rol de moderador.`;
  }
  await db.from("room_members").upsert(
    { room_id: room.id, uid: target.uid, role: "moderator" },
    { onConflict: "room_id,uid" },
  );
  await db.from("mod_actions").insert({
    actor_uid: botUid,
    target_uid: target.uid,
    room_id: room.id,
    action: "role",
    detail: "moderator",
  });
  return `¡Hecho! 🛡️ ${target.nickname} es ahora moderador/a de la ` +
    `sala ${room.name}, por orden de ${asker!.nick}. Quedó registrado.`;
}

// ---------- Solicitudes con folio (Fase A, migración v1.41) ----------
// Lo que Nova no ejecuta (ser dueño de sala, una revisión de
// otra sala) y el interés comercial en la empresa ya no se
// derivan en vacío: se registran en agent_requests y se
// responde con folio. Detección determinista, como las órdenes.

type AgentRequest = {
  kind: "lead" | "room_owner" | "review";
  roomText?: string;
};

function parseRequest(body: string): AgentRequest | null {
  const t = normalize(body).trim();
  // Interés comercial: contratar los servicios de la empresa o
  // pedir su contacto. (La pregunta de Mario, textual, calza:
  // «quiero contratar los servicios de la empresa…».)
  if (
    /(quiero|quisiera|necesito|busco|me interesa) (contratar|contrat)/
      .test(t) ||
    /contratar (los |tus |sus )?servicios/.test(t) ||
    /(contacto|correo|email) de la empresa/.test(t) ||
    /cotiza(r|cion)/.test(t)
  ) {
    return { kind: "lead" };
  }
  // Petición de dueño de sala en primera persona. NO calza la
  // pregunta de información («¿cómo puedo ser dueño…?») ni la
  // pregunta de capacidad de Mario («quisiera que le otorgues
  // rango de dueño a una cuenta»: tras «quisiera» no viene
  // «ser dueño»).
  const om = t.match(
    /(?:quiero|quisiera|me gustaria|deseo) ser (?:el |la )?(duen[oa]|administrador(?:a)?|encargad[oa]) (?:de|del) (?:la )?sala\s*(.*)$/,
  );
  if (om) return { kind: "room_owner", roomText: (om[2] ?? "").trim() };
  if (/(quiero|quisiera) (?:tener|administrar) (?:la|una) sala/.test(t)) {
    return { kind: "room_owner", roomText: "" };
  }
  // Pedido de revisar otra sala (la prueba de Colombia de
  // Mario). Nova no ve otras salas: se explica el porqué y se
  // registra la revisión para el Staff. Patrones estrechos
  // para no capturar pedidos de ayuda («revisa por qué no
  // puedo entrar a la sala» NO calza).
  if (
    /(revisa|revisar|revisen|chequea|mira)\b[^.?!]{0,40}\bconversacion\b/
        .test(t) ||
    /(revisa|revisar|revisen|chequea|mira) (la |una |esa )?sala\b/
        .test(t) ||
    /que (pasa|esta pasando) en (la )?sala/.test(t)
  ) {
    const rm = t.match(/sala\s+([a-z0-9 _-]+?)(?:\?|$)/);
    const roomText = rm
      ? rm[1].trim().replace(/\s+(por favor|gracias)$/, "")
      : "";
    return { kind: "review", roomText };
  }
  return null;
}

async function registerRequest(
  db: DB,
  req: AgentRequest,
  asker: Asker | null,
  m: { sender_uid: string; sender_nickname: string; body: string },
  roomName: string | null,
): Promise<number | null> {
  const detail = (req.kind === "review" && roomName)
    ? `Revisión pedida de la sala ${roomName}: ${m.body}`
    : m.body;
  const { data, error } = await db.from("agent_requests").insert({
    kind: req.kind,
    uid: m.sender_uid,
    nickname: asker?.nick ?? m.sender_nickname,
    detail: detail.slice(0, 500),
  }).select("id").single();
  if (error || !data) return null;
  return Number(data.id);
}

function requestReply(
  req: AgentRequest,
  asker: Asker | null,
  folio: number | null,
  roomName: string | null,
): string {
  const folioTxt = folio !== null ? ` (folio #${folio})` : "";
  if (req.kind === "lead") {
    const contact = `El contacto público de la empresa es ` +
      `support@getonechat.com y su sitio https://getonechat.com 📩`;
    if (asker?.role === "owner") {
      return `Jaja, Zeeth, ¡si la empresa es tuya! 😄 Igual te dejo ` +
        `el dato que entrego cuando alguien pregunta: ${contact} ` +
        `Y para probar el sistema, registré tu interés como ` +
        `interesado${folioTxt}: así quedaría anotado un cliente real.`;
    }
    return `¡Con gusto! La empresa detrás de ONEchat es el estudio ` +
      `de servicios digitales de Zeeth e Ingeniería: software a ` +
      `medida, diseño web, agentes de IA para atención de clientes ` +
      `(como yo), nube administrada y respaldos. ${contact}` +
      (folio !== null
        ? ` Y ya registré tu interés${folioTxt}: el dueño lo ` +
          `revisará y te contactará. ¿Me cuentas qué necesitas para ` +
          `tu negocio? Así el registro queda completo.`
        : ` Déjame aquí qué necesitas y el equipo te contactará.`);
  }
  if (req.kind === "room_owner") {
    const sala = roomName ? `la sala ${roomName}` : "una sala";
    return `¡Anotado! 📋 Registré tu solicitud para ser dueño/a de ` +
      `${sala}${folioTxt}. La revisan el dueño y el Staff; si la ` +
      `aprueban, el ascenso se aplica y queda registrado. ` +
      (roomName
        ? `Mientras tanto, participa en ${roomName}: la actividad y ` +
          `los logros suman a tu favor 🏆`
        : `¿De qué sala? Déjala aquí y la agrego a tu solicitud.`);
  }
  // review
  const sala = roomName ? `la sala ${roomName}` : "otra sala";
  return `Eso no lo puedo hacer, y te explico por qué: por diseño y ` +
    `privacidad solo leo esta sala Ayuda; no tengo acceso a las ` +
    `conversaciones de ${sala} 🔒 ` +
    (folio !== null
      ? `Lo que sí hice fue registrar tu solicitud de revisión` +
        `${folioTxt} para que el Staff la vea y pueda entrar a mirar. `
      : `Déjala aquí y el Staff la verá al entrar. `) +
    `Y si es algo urgente o un caso de acoso, el botón Reportar ` +
    `adjunta la evidencia al instante.`;
}

// ---------- Memoria por usuario (Fase B, migración v1.42) ----------
// Ficha viva en agent_user_memory: Nova recuerda a cada persona
// (visitas, temas, última vez) y el estado real de sus
// solicitudes en agent_requests, para reconocerla al volver y
// retomar lo pendiente sin que lo repita. Solo datos públicos
// del chat; nada de nombres reales ni de fuera de ONEchat.
//
// Memoria FIJA (v1.50, pedido de Mario 2026-12-07): la columna
// pinned_topics guarda hechos PERMANENTES de la persona,
// definidos solo por el dueño vía SQL. Nova los inyecta siempre
// (memoryLine) y los nombra en su respuesta determinista de
// memoria (memoryAnswer). touchMemory jamás los escribe: su
// upsert no incluye la columna, así que la rotación de temas
// no puede borrarlos. Respaldo previo al cambio:
// backups/2026-12-07-pre-v1.50/ (despliegue 23).

type UserMemory = {
  interactions: number;
  firstSeenAt: string;
  lastSeenAt: string;
  topics: { t: string; at: string }[];
  lastTopic: string | null;
  pinned: string[];
};

async function memoryFor(db: DB, uid: string): Promise<UserMemory | null> {
  // v1.50: si la columna pinned_topics aún no existe en algún
  // entorno (migración sin aplicar), se reintenta sin ella y la
  // memoria rotativa sigue viva: degradación elegante, nunca
  // una Nova sin memoria por un despliegue desordenado.
  let res = await db.from("agent_user_memory")
    .select(
      "interactions, first_seen_at, last_seen_at, topics, " +
        "last_topic, pinned_topics",
    )
    .eq("uid", uid).maybeSingle();
  if (res.error) {
    res = await db.from("agent_user_memory")
      .select("interactions, first_seen_at, last_seen_at, topics, last_topic")
      .eq("uid", uid).maybeSingle();
  }
  const data = res.data;
  if (!data) return null;
  return {
    interactions: Number(data.interactions ?? 0),
    firstSeenAt: data.first_seen_at,
    lastSeenAt: data.last_seen_at,
    topics: Array.isArray(data.topics) ? data.topics : [],
    lastTopic: data.last_topic ?? null,
    pinned: Array.isArray(data.pinned_topics)
      ? data.pinned_topics.filter((x: unknown) => typeof x === "string")
      : [],
  };
}

type MyRequest = {
  id: number;
  kind: string;
  detail: string;
  status: string;
  resolved_by: string | null;
  resolution_note: string | null;
  created_at: string;
  updated_at: string;
};

async function requestsFor(db: DB, uid: string): Promise<MyRequest[]> {
  const { data } = await db.from("agent_requests")
    .select(
      "id, kind, detail, status, resolved_by, resolution_note, " +
        "created_at, updated_at",
    )
    .eq("uid", uid).order("id", { ascending: false }).limit(3);
  return (data ?? []) as MyRequest[];
}

const REQUEST_KIND_ES: Record<string, string> = {
  lead: "interés en los servicios de la empresa",
  room_owner: "solicitud de dueño de sala",
  review: "solicitud de revisión",
  other: "solicitud",
};

function requestStatusEs(r: MyRequest): string {
  // El estado REAL del panel de folios (v1.47): si el Staff ya
  // resolvió, Nova lo cuenta con el nick de quien resolvió y
  // la fecha — el usuario pregunta y ella consulta la tabla.
  const quien = r.resolved_by ? ` por ${r.resolved_by}` : " por el Staff";
  const d = new Date(r.updated_at);
  const fecha = isNaN(d.getTime())
    ? ""
    : ` (el ${d.getDate()}/${d.getMonth() + 1})`;
  // v1.48: si el Staff dejó el MOTIVO de la resolución, Nova lo
  // cuenta — para eso lo escribió quien resolvió.
  const nota = r.resolution_note
    ? `: «${r.resolution_note}»`
    : "";
  if (r.status === "done") return `ya fue atendida${quien}${fecha}${nota}`;
  if (r.status === "rejected") {
    return `no fue aprobada${quien}${fecha}${nota}`;
  }
  return "sigue pendiente de revisión";
}

function memoryLine(mem: UserMemory | null, reqs: MyRequest[]): string {
  const parts: string[] = [];
  // v1.50: la memoria FIJA va primero y vale siempre, haya o no
  // temas rotativos recientes.
  if (mem && mem.pinned.length) {
    parts.push(
      `[Lo que SIEMPRE recuerdas de esta persona (memoria fija, ` +
        `definida por el dueño; tenlo presente en cada respuesta): ` +
        `${mem.pinned.join("; ")}.]`,
    );
  }
  if (mem && mem.interactions > 0) {
    const hoursAway =
      (Date.now() - new Date(mem.lastSeenAt).getTime()) / 3600000;
    const temas = mem.topics.map((x) => x.t).filter(Boolean).slice(0, 3);
    parts.push(
      `[Memoria PERSONAL de quien pregunta (solo estos temas ` +
      `son los suyos): te ha hablado ${mem.interactions} ` +
      `vez/veces. Temas que ha preguntado: ` +
      `${temas.length ? temas.join("; ") : "(sin temas claros)"}. ` +
      (hoursAway >= 2
        ? `Vuelve tras un tiempo: reconócelo con naturalidad ` +
          `(«qué bueno verte de nuevo») y retoma su tema si calza.]`
        : `La conversación es reciente: sigue el hilo sin volver ` +
          `a presentarte.]`),
    );
  }
  if (reqs.length) {
    const list = reqs.map((r) =>
      `#${r.id} (${REQUEST_KIND_ES[r.kind] ?? "solicitud"}): ` +
      requestStatusEs(r)).join("; ");
    parts.push(`[Sus solicitudes registradas: ${list}. Si pregunta ` +
      `por alguna, respóndele con su estado real.]`);
  }
  return parts.join("\n");
}

// «¿En qué quedó mi solicitud?»: respuesta determinista con el
// estado real (nunca inventado por el LLM).
function isMyRequestQuestion(body: string): boolean {
  const t = normalize(body);
  return /(mi|mis) (solicitud|folio|pedido|registro)/.test(t) ||
    /en que quedo/.test(t) ||
    /que paso con (mi solicitud|mi folio|lo que pedi)/.test(t) ||
    /estado de mi/.test(t);
}

function myRequestAnswer(reqs: MyRequest[]): string {
  if (!reqs.length) {
    return `Todavía no tienes solicitudes registradas conmigo 📋 ` +
      `Si quieres ser dueño/a de una sala, pedir una revisión o ` +
      `dejar un interés en la empresa, déjalo aquí y te doy tu folio.`;
  }
  const lines = reqs.map((r) =>
    `• Folio #${r.id} — ${REQUEST_KIND_ES[r.kind] ?? "solicitud"}: ` +
    `${requestStatusEs(r)}.`);
  return `Esto es lo que tienes registrado conmigo 📋\n` +
    `${lines.join("\n")}\n` +
    (reqs.some((r) => r.status === "pending")
      ? `Las pendientes las revisan el dueño y el Staff; en cuanto ` +
        `se resuelvan, te lo cuento aquí mismo.`
      : `Si necesitas algo más, déjalo aquí y lo registramos.`);
}

// «¿De qué estábamos hablando?»: respuesta DETERMINISTA desde
// la memoria personal de quien pregunta (Fase C, corrección
// del defecto cazado por Mario el 2026-12-05: el LLM mezclaba
// la conversación de la sala con la memoria personal y hasta
// inventaba la respuesta pendiente). Nunca pasa por el LLM.
function isMemoryQuestion(body: string): boolean {
  const t = normalize(body);
  return /de que (estabamos|estábamos) hablando/.test(t) ||
    /de que hablamos/.test(t) ||
    /recuerdas (lo que|de que|nuestra)/.test(t) ||
    /recuerdas\b[^?]{0,30}\b(hablando|hablamos|convers)/.test(t) ||
    /que (te|le) (pregunte|pregunté|pedi|pedí) (antes|la otra vez)/
      .test(t) ||
    /lo que (hablamos|conversamos) (antes|la otra vez)/.test(t);
}

function memoryAnswer(
  nick: string, mem: UserMemory | null, reqs: MyRequest[],
): string {
  if (!mem || mem.interactions === 0) {
    return `Contigo todavía no habíamos conversado por aquí, ` +
      `${nick} 🤖 Esta es de nuestras primeras charlas. ` +
      `Pregúntame lo que necesites de ONEchat y empiezo a ` +
      `recordarte desde ya.`;
  }
  const temas = mem.topics.map((x) => x.t).filter(Boolean).slice(0, 3);
  let s = `Claro que te recuerdo, ${nick} 🤖 Hemos hablado ` +
    `${mem.interactions} vez/veces por aquí.`;
  if (mem.pinned.length) {
    s += ` Y hay cosas tuyas que tengo siempre presentes: ` +
      `${mem.pinned.join("; ")}.`;
  }
  if (temas.length) {
    s += ` Tus temas han sido: ${temas.join("; ")}.`;
  }
  if (reqs.length) {
    const list = reqs.map((r) =>
      `#${r.id} (${REQUEST_KIND_ES[r.kind] ?? "solicitud"}): ` +
      requestStatusEs(r)).join("; ");
    s += ` Y tienes registrado: ${list}.`;
  }
  return s + ` ¿Seguimos con algo de eso o vamos a otra cosa?`;
}

// Tema de la interacción para la memoria: la clave más larga de
// la mejor entrada de la KB, o un extracto de la pregunta.
function topicOf(kb: KBEntry[], body: string): string {
  const t = " " + normalize(body) + " ";
  let best: { key: string; score: number } | null = null;
  for (const e of kb) {
    let score = 0;
    let longest = "";
    for (const k of e.keys) {
      if (t.includes(normalize(k))) {
        score += Math.max(2, k.split(" ").length);
        if (k.length > longest.length) longest = k;
      }
    }
    if (score >= 2 && (!best || score > best.score)) {
      best = { key: longest, score };
    }
  }
  if (best) return best.key;
  return body.trim().slice(0, 60);
}

async function touchMemory(
  db: DB, uid: string, nick: string, topic: string,
): Promise<void> {
  try {
    const prev = await memoryFor(db, uid);
    const nowIso = new Date().toISOString();
    const topics = [{ t: topic, at: nowIso },
      ...((prev?.topics ?? []).filter((x) => x.t !== topic))].slice(0, 5);
    // v1.50: este upsert NO incluye pinned_topics a propósito:
    // la memoria fija no se toca desde aquí y sobrevive a la
    // rotación; en filas nuevas la columna nace en '[]'.
    await db.from("agent_user_memory").upsert({
      uid,
      nickname: nick,
      first_seen_at: prev?.firstSeenAt ?? nowIso,
      last_seen_at: nowIso,
      interactions: (prev?.interactions ?? 0) + 1,
      topics,
      last_topic: topic,
      updated_at: nowIso,
    }, { onConflict: "uid" });
  } catch (e) {
    console.error("touchMemory:", e);
  }
}

// ---------- Fase C: conciencia de entorno y aprendizaje ----------
// Decisión de Mario (2026-12-05): resúmenes de sala con alcance
// A3 (dueño + Staff + dueños de sala, cada dueño solo la suya) y
// detalle B2 (temas + actividad + hechos notables), ventana de
// 24 h, SOLO datos agregados: jamás citas, jamás opiniones
// atribuidas, jamás privados. Sin autoridad, el pedido cae al
// flujo de solicitudes como revisión (folio), como antes.

function parseSummaryRequest(body: string): string | null {
  const t = normalize(body).trim();
  const pats = [
    /(?:resumen|resume|resumeme) (?:de |del )?(?:la )?sala\s+(.+)/,
    /(?:que|qué) (?:esta|está) pasando en (?:la )?sala\s+(.+)/,
    /(?:que|qué) (?:ha|han) pasado en (?:la )?sala\s+(.+)/,
    /actividad (?:de|en) (?:la )?sala\s+(.+)/,
    /(?:como|qué tal) (?:esta|anda) (?:la )?sala\s+(.+)/,
    /(?:revisa|revisar|chequea|mira)\b[^.?!]{0,40}\bsala\s+(.+)/,
  ];
  for (const p of pats) {
    const m = t.match(p);
    if (m) return m[1].replace(/\?+$/, "").trim();
  }
  return null;
}

const STOPWORDS = new Set((
  "que los las una uno unos unas con por para del desde esta este " +
  "esto eso esa ese como pero mas muy ya si no se su sus al lo le " +
  "les me mi tu te nos yo el la de en y a o u es son fue ser han ha " +
  "hay sin sobre entre hasta cuando donde quien quienes cual " +
  "tambien porque pues bueno bien mal gracias hola chao todos " +
  "todas algo nada alguien nadie siempre nunca ahora aqui ahi " +
  "entonces creo quiero quieres puede pueden hacer dice dijo van " +
  "voy esta estan estaba dia hoy ayer manana noche tarde cosa " +
  "cosas gente persona personas vez veces otro otra otros otras " +
  "mismo misma tan tanto toda todo eso ello usted ustedes"
).split(" "));

// Palabras más repetidas (temas aproximados, sin citar a nadie):
// fuera stopwords, fuera nicks de la sala, mínimo 4 letras y
// al menos 2 apariciones.
function topWords(bodies: string[], nicks: Set<string>): string[] {
  const freq = new Map<string, number>();
  for (const b of bodies) {
    for (const w of normalize(b).split(/[^a-z0-9]+/)) {
      if (w.length < 4 || STOPWORDS.has(w) || nicks.has(w)) continue;
      if (/^\d+$/.test(w)) continue;
      freq.set(w, (freq.get(w) ?? 0) + 1);
    }
  }
  return [...freq.entries()]
    .filter(([, n]) => n >= 2)
    .sort((a, b) => b[1] - a[1])
    .slice(0, 6)
    .map(([w]) => w);
}

// Resumen agregado de una sala (últimas 24 h). Los hechos viajan
// al LLM como bloque agregado y anónimo; si el LLM no está, sale
// la versión determinista con los mismos datos.
async function roomSummary(
  db: DB,
  room: RoomRow,
  systemPrompt: string = SYSTEM_PROMPT,
): Promise<string> {
  const since = new Date(Date.now() - 24 * 3600 * 1000).toISOString();
  const { data: msgs } = await db.from("room_messages")
    .select("sender_uid, sender_nickname, body")
    .eq("room_id", room.id).eq("kind", "text")
    .gte("created_at", since)
    .order("created_at", { ascending: false }).limit(300);
  const rows = msgs ?? [];
  if (rows.length === 0) {
    return `La sala ${room.name} estuvo tranquila en las últimas ` +
      `24 horas: sin mensajes registrados 🌙 Cuando haya ` +
      `movimiento, te cuento.`;
  }
  const authors = new Map<string, string>();
  for (const r of rows) {
    if (r.sender_uid) authors.set(r.sender_uid, r.sender_nickname ?? "");
  }
  const { count: newMembers } = await db.from("room_members")
    .select("uid", { count: "exact", head: true })
    .eq("room_id", room.id).gte("joined_at", since);
  const { data: mods } = await db.from("mod_actions")
    .select("action").eq("room_id", room.id).gte("created_at", since);
  let achCount = 0;
  if (authors.size > 0) {
    const { count } = await db.from("user_achievements")
      .select("uid", { count: "exact", head: true })
      .in("uid", [...authors.keys()]).gte("unlocked_at", since);
    achCount = count ?? 0;
  }
  const words = topWords(
    rows.map((r: { body: string }) => r.body ?? ""),
    new Set([...authors.values()].map((n) => normalize(n))),
  );
  const facts =
    `[RESUMEN DE SALA (últimas 24 h, datos agregados y anónimos): ` +
    `sala ${room.name}; ${rows.length} mensajes; ` +
    `${authors.size} personas activas; ${newMembers ?? 0} miembros ` +
    `nuevos; ${achCount} logros desbloqueados por su gente; ` +
    `${(mods ?? []).length} acciones de moderación. Palabras más ` +
    `repetidas: ${words.join(", ") || "(sin temas claros)"}. ` +
    `Describe los temas desde esas palabras y los datos, SIN ` +
    `citar mensajes, SIN atribuir opiniones a personas y SIN ` +
    `nombrar usuarios.]`;
  const composed = await askLLM(
    `Resume la actividad reciente de la sala ${room.name}.`, facts,
    systemPrompt);
  if (composed) return composed;
  return `En las últimas 24 horas, la sala ${room.name} tuvo ` +
    `${rows.length} mensajes de ${authors.size} personas 🌎` +
    (words.length ? ` Se habló sobre todo de: ${words.join(", ")}.` : "") +
    ` Hubo ${newMembers ?? 0} miembros nuevos y ${achCount} logros ` +
    `desbloqueados entre su gente.`;
}

// ---------- Brechas de conocimiento (Fase C) ----------
// Todo lo que Nova no supo responder queda en
// agent_knowledge_gaps (v1.46); el reporte lo piden el dueño o
// el Staff y lista las preguntas reales de los últimos 7 días.
function isGapsRequest(body: string): boolean {
  const t = normalize(body);
  return /brechas|no supiste|preguntas sin respuesta|que no sabes|qué no sabes|no pudiste responder/
    .test(t);
}

async function gapsAnswer(db: DB): Promise<string> {
  const since = new Date(Date.now() - 7 * 24 * 3600 * 1000).toISOString();
  const { data } = await db.from("agent_knowledge_gaps")
    .select("question, nickname, created_at")
    .gte("created_at", since)
    .order("created_at", { ascending: false }).limit(30);
  const rows = data ?? [];
  if (rows.length === 0) {
    return `Esta semana no registré preguntas sin respuesta 📚 ` +
      `Todo lo que me preguntaron en Ayuda tuvo respuesta.`;
  }
  const lines = rows.slice(0, 8).map((
    r: { question: string; nickname: string }, i: number,
  ) => `${i + 1}) «${(r.question ?? "").slice(0, 80)}» — ${r.nickname ?? "alguien"}`);
  return `Mi reporte de brechas de los últimos 7 días 📚: ` +
    `${rows.length} pregunta${rows.length === 1 ? "" : "s"} sin respuesta.\n` +
    lines.join("\n") +
    `\nEl conocimiento nuevo entra a mi base solo con aprobación ` +
    `del dueño: dime cuáles respondo desde ahora y cómo.`;
}

// deno-lint-ignore no-explicit-any
type DB = any;

async function getState(db: DB, key: string) {
  const { data } = await db.from("bot_state").select("value").eq("key", key)
    .maybeSingle();
  return data?.value ?? {};
}

async function setState(db: DB, key: string, value: unknown) {
  await db.from("bot_state").upsert({
    key,
    value,
    updated_at: new Date().toISOString(),
  });
}

// Reclamo de idempotencia con recuperación (defecto hallado
// en la batería 4, 2026-12-05): si una pasada moría DESPUÉS de
// registrar la acción pero ANTES de publicar la respuesta, el
// registro quedaba huérfano y la pregunta se trataba como
// respondida para siempre (le pasó a la pregunta de Ingeniería
// de las 23:13 UTC). Al reclamar: si el registro ya existe, se
// verifica si la respuesta de Nova quedó publicada en la sala
// (un mensaje suyo posterior a la pregunta); si no hay
// respuesta, el registro es huérfano: se borra y la pregunta
// se procesa como nueva.
async function claimAction(
  db: DB, kind: string, msgId: number, roomId: string,
  uid: string, botUid: string,
): Promise<boolean> {
  const ins = () =>
    db.from("bot_actions").insert({
      kind, ref_message_id: msgId, room_id: roomId, uid,
    });
  const { error } = await ins();
  if (!error) return true;
  const { data: posted } = await db.from("room_messages")
    .select("id")
    .eq("room_id", roomId)
    .eq("sender_uid", botUid)
    .gt("id", msgId)
    .limit(1);
  if (posted && posted.length > 0) return false; // sí se respondió
  await db.from("bot_actions").delete()
    .eq("kind", kind).eq("ref_message_id", msgId);
  const retry = await ins();
  return !retry.error;
}

async function processRoom(
  db: DB,
  rt: TenantRuntime,
  roomId: string,
  globalSkip: string[],
) {
  const botUid: string = rt.botUid;
  const botNick: string = rt.botNick;
  const onechat = rt.features.onechat;
  const skip = new Set<string>([botUid, UNO_UID, ...globalSkip]);

  const summary = { processed: 0, answered: 0, escalated: 0, skipped: 0, actions: 0 };

  // Última publicación de Nova en la sala — SOLO alimenta la
  // regla del saludo único (no saludar dos veces seguidas); ya
  // no limita nada (v1.43: Ayuda sin límites anti-spam).
  let lastPostAt = 0;
  {
    const { data } = await db.from("room_messages")
      .select("created_at")
      .eq("room_id", roomId)
      .eq("sender_uid", botUid)
      .order("created_at", { ascending: false })
      .limit(1);
    if (data?.[0]) lastPostAt = new Date(data[0].created_at).getTime();
  }

  const cursor = await getState(db, rt.cursorKey);
  let lastId = Number(cursor.last_id ?? 0);
  const { data: messages } = await db.from("room_messages")
    .select("id, room_id, sender_uid, sender_nickname, body, kind, created_at")
    .eq("room_id", roomId)
    .gt("id", lastId)
    .eq("kind", "text")
    .order("id", { ascending: true })
    .limit(50);

  // Memoria breve de conversación: los últimos mensajes de la
  // sala viajan como contexto al LLM para que Nova siga el
  // hilo (continuaciones, «¿y eso cómo se pide?», «hazlo»).
  const { data: recentRows } = await db.from("room_messages")
    .select("id, sender_nickname, body, created_at")
    .eq("room_id", roomId)
    .eq("kind", "text")
    .order("id", { ascending: false })
    .limit(12);
  const historyFor = (beforeId: number): string => {
    const lines = (recentRows ?? [])
      .filter((r: { id: number }) => r.id < beforeId)
      .slice(0, 6).reverse()
      .map((r: { sender_nickname: string; body: string }) =>
        `${r.sender_nickname} dijo: ${(r.body ?? "").slice(0, 140)}`);
    return lines.length
      ? `[Conversación reciente de la sala (escriben VARIAS ` +
        `personas; cada línea dice quién la escribió; NO es el ` +
        `historial de quien pregunta: jamás le atribuyas lo que ` +
        `escribió otra persona):\n${lines.join("\n")}]`
      : "";
  };

  for (const m of messages ?? []) {
    summary.processed++;
    // El cursor avanza SOLO cuando el mensaje queda resuelto
    // (respondido o descartado por regla permanente). Si un
    // tope transitorio bloquea la respuesta, se corta el bucle
    // SIN avanzar: la pregunta queda pendiente para la próxima
    // pasada (el tope demora la respuesta, no la borra).
    if (!m.sender_uid || skip.has(m.sender_uid)) {
      lastId = Math.max(lastId, m.id);
      continue;
    }
    const body = (m.body ?? "").trim();
    if (!body || body.startsWith("!")) {   // comandos: de UNO
      lastId = Math.max(lastId, m.id);
      continue;
    }
    // Las órdenes del catálogo v1 y las solicitudes de la
    // Fase A no siempre tienen forma de pregunta: pasan la
    // puerta igual que una pregunta.
    const order = onechat ? parseOrder(body) : null;
    const summaryRoomText = (order || !onechat) ? null : parseSummaryRequest(body);
    let request = (order || !onechat) ? null : parseRequest(body);
    // Mensaje dirigido a OTRA persona (@nick al inicio): no es
    // para Nova, aunque la mencione de pasada — solo entra si
    // trae una pregunta directa para ella. (En vivo, Mario le
    // escribió a Ingeniería sobre Nova y Nova respondió por
    // ella, en tercera persona.)
    const tGate = normalize(body);
    const atMatch = body.match(/^@([A-Za-z0-9_]+)/);
    const addressedElsewhere = !!atMatch &&
      atMatch[1].toLowerCase() !== "nova" &&
      !(tGate.includes("?") && /\bnova\b/.test(tGate));
    if (addressedElsewhere) {
      lastId = Math.max(lastId, m.id);
      continue;
    }
    // Carril de conversación: mencionar a Nova sin preguntar,
    // o seguir el hilo tras una respuesta suya, ya no cae en
    // el descarte — Nova conversa, no solo atiende preguntas.
    const convo = !order && !request && summaryRoomText === null &&
      !isQuestion(body) &&
      (/\bnova\b/.test(tGate) ||
        isContinuation(m, recentRows, botNick));
    if (!order && !request && summaryRoomText === null &&
      !isQuestion(body) && !convo) {
      lastId = Math.max(lastId, m.id);
      continue;
    }
    // Contexto de quien pregunta (nick, rango, logros,
    // conectados): el reconocimiento viaja con la pregunta y
    // el rango real autoriza (o no) las acciones del catálogo.
    const asker = await askerContext(db, m.sender_uid);
    // Fase B: su memoria y sus solicitudes viajan con la
    // pregunta (reconocimiento, continuidad y estado real).
    const mem = await memoryFor(db, m.sender_uid);
    const myReqs = onechat ? await requestsFor(db, m.sender_uid) : [];

    // ---------- Órdenes del catálogo v1 ----------
    // Se registran con su propio kind (idempotencia por el
    // mensaje que las disparó) y se ejecutan o se rechazan
    // según el rol de la cuenta que ordena.
    if (order) {
      const claimed = await claimAction(db,
        order.type === "announce" ? "ai_announce" : "ai_promote",
        m.id, roomId, m.sender_uid, botUid);
      if (!claimed) {
        lastId = Math.max(lastId, m.id);
        continue;
      }
      const reply = await handleOrder(db, botUid, asker, order);
      const { error } = await db.from("room_messages").insert({
        room_id: roomId,
        sender_uid: botUid,
        sender_nickname: botNick,
        body: reply,
        kind: "text",
      });
      if (!error) {
        lastPostAt = Date.now();
        summary.actions++;
        await touchMemory(db, m.sender_uid,
          asker?.nick ?? m.sender_nickname, "orden del catálogo");
      }
      lastId = Math.max(lastId, m.id);
      continue;
    }

    // ---------- Resúmenes de sala (Fase C) ----------
    // Alcance A3: dueño global, Staff o el dueño de ESA sala.
    // Con autoridad, Nova resume desde datos agregados en vivo;
    // sin autoridad, el pedido cae al flujo de solicitudes como
    // revisión (folio), sin filtrar contenido de la sala.
    if (summaryRoomText !== null) {
      const room = await matchRoom(db, summaryRoomText);
      const isBossC = !!asker &&
        (asker.role === "owner" || asker.role === "staff");
      const isRoomOwner = !!room && room.owner_uid === m.sender_uid;
      if (isBossC || isRoomOwner) {
        const claimed = await claimAction(db, "ai_summary",
          m.id, roomId, m.sender_uid, botUid);
        if (!claimed) {
          lastId = Math.max(lastId, m.id);
          continue;
        }
        const reply = room
          ? await roomSummary(db, room, rt.systemPrompt)
          : `No encontré la sala «${summaryRoomText}» 🤔 Revisa el ` +
            `nombre y lo intentamos de nuevo.`;
        const { error } = await db.from("room_messages").insert({
          room_id: roomId,
          sender_uid: botUid,
          sender_nickname: botNick,
          body: reply,
          kind: "text",
        });
        if (!error) {
          lastPostAt = Date.now();
          summary.actions++;
          await touchMemory(db, m.sender_uid,
            asker?.nick ?? m.sender_nickname, "resumen de sala");
        }
        lastId = Math.max(lastId, m.id);
        continue;
      }
      if (!request) {
        request = { kind: "review", roomText: summaryRoomText };
      }
    }

    // ---------- Solicitudes con folio (Fase A) ----------
    // Se registran en agent_requests (folio = id) y en
    // bot_actions (idempotencia), y se responden con el
    // contacto, el folio o la explicación con su porqué.
    if (request) {
      const claimed = await claimAction(db, "ai_request",
        m.id, roomId, m.sender_uid, botUid);
      if (!claimed) {
        lastId = Math.max(lastId, m.id);
        continue;
      }
      let roomName: string | null = null;
      if (request.roomText) {
        const room = await matchRoom(db, request.roomText);
        roomName = room ? room.name : request.roomText;
      }
      const folio = await registerRequest(db, request, asker, m, roomName);
      const reply = requestReply(request, asker, folio, roomName);
      const { error } = await db.from("room_messages").insert({
        room_id: roomId,
        sender_uid: botUid,
        sender_nickname: botNick,
        body: reply,
        kind: "text",
      });
      if (!error) {
        lastPostAt = Date.now();
        summary.actions++;
        await touchMemory(db, m.sender_uid,
          asker?.nick ?? m.sender_nickname,
          `solicitud: ${REQUEST_KIND_ES[request.kind] ?? request.kind}`);
      }
      lastId = Math.max(lastId, m.id);
      continue;
    }

    // Tope por pasada (seguro contra timeouts de la función):
    // el resto queda pendiente para la pasada siguiente.
    if (summary.answered >= 5) {
      summary.skipped++;
      break;
    }
    // Idempotencia: registrar antes de publicar (con
    // recuperación de registros huérfanos, ver claimAction).
    const claimed = await claimAction(db, "ai_answer",
      m.id, roomId, m.sender_uid, botUid);
    if (!claimed) {
      lastId = Math.max(lastId, m.id);
      continue;
    }

    const ctx = asker ? contextLine(asker) : null;
    // Fase A: hechos recuperados (la KB como conocimiento, no
    // como guion) y aviso de saludo único cuando Nova ya
    // respondió hace poco en esta misma conversación.
    const facts = retrieveFacts(rt.kb, body);
    const factsLine = facts
      ? `[HECHOS verificados sobre el tema (compón la respuesta ` +
        `desde ellos, con tus palabras):\n${facts}]`
      : `[Sin hechos específicos sobre este tema en tu conocimiento.]`;
    const greetLine = (lastPostAt > 0 &&
        Date.now() - lastPostAt < 10 * 60 * 1000)
      ? `[Ya respondiste hace poco en esta conversación: NO ` +
        `vuelvas a saludar; entra directo a la respuesta.]`
      : "";
    const memLine = memoryLine(mem, myReqs);
    // Fase C: bienvenida de primera vez (sin memoria previa) y
    // celebración de logros desbloqueados desde la última visita.
    const welcomeLine = onechat && !mem
      ? `[Es la primera vez que esta persona te habla en Ayuda: ` +
        `dale una bienvenida breve y cálida y, si encaja, un ` +
        `primer paso concreto (registrar su cuenta si es invitada, ` +
        `visitar la General o ver sus logros).]`
      : "";
    let celebrateLine = "";
    if (onechat && mem) {
      const { data: newAch } = await db.from("user_achievements")
        .select("achievement_key, unlocked_at").eq("uid", m.sender_uid)
        .gt("unlocked_at", mem.lastSeenAt)
        .order("unlocked_at", { ascending: false }).limit(1);
      if (newAch && newAch.length > 0) {
        const nm = ACH_NAMES[newAch[0].achievement_key] ??
          newAch[0].achievement_key;
        celebrateLine = `[Esta persona desbloqueó el logro «${nm}» ` +
          `desde su última visita: celébralo brevemente si encaja ` +
          `en la conversación.]`;
      }
    }
    const convoLine = convo
      ? `[Están CONVERSANDO contigo, no pidiéndote un dato: ` +
        `responde al hilo con tu personalidad, breve (1–2 ` +
        `líneas), siguiendo la broma o el comentario. NO ` +
        `reconduzcas a «¿en qué tema te ayudo?» ni ofrezcas ` +
        `ayuda genérica: conversa. Si te reclaman algo (que ` +
        `te quedaste muda, que fallaste), reconócelo en ` +
        `primera persona con ingenio y sigue el hilo.]`
      : "";
    const fullCtx = [historyFor(m.id), ctx, memLine, factsLine,
      greetLine, welcomeLine, celebrateLine, convoLine]
      .filter(Boolean).join("\n") || null;

    // Respuesta: identidad, conectados, fichas y recomendaciones
    // se resuelven con datos en vivo (sin LLM: siempre correctos
    // y completos); el resto va al LLM con control de
    // completitud (si sale cortada, un reintento; si sigue
    // cortada, la respuesta local de la KB o el recorte a la
    // última oración entera).
    let reply: string | null = null;
    if (onechat && asker && isIdentityQuestion(body)) {
      reply = identityAnswer(asker);
    } else if (onechat && asker && isCountQuestion(body)) {
      reply = `Ahora mismo hay ~${asker.online} personas activas ` +
        `en ONEchat 👋 (actividad de los últimos minutos).`;
    }
    if (reply === null && onechat && isMemoryQuestion(body)) {
      reply = memoryAnswer(asker?.nick ?? m.sender_nickname,
        mem, myReqs);
    }
    if (reply === null && onechat && isMyRequestQuestion(body)) {
      reply = myRequestAnswer(myReqs);
    }
    if (reply === null && onechat && isGapsRequest(body)) {
      reply = (asker && (asker.role === "owner" || asker.role === "staff"))
        ? await gapsAnswer(db)
        : `El reporte de brechas es del dueño y el Staff 🙌 Es el ` +
          `registro de lo que no supe responder, para mejorar mi ` +
          `conocimiento con su aprobación.`;
    }
    if (reply === null && onechat) reply = await lookupAnswer(db, body);
    if (reply === null && onechat && isRecommendRequest(body)) {
      reply = (asker && (asker.role === "owner" || asker.role === "staff"))
        ? await recommendAnswer(db)
        : `La evaluación de ascensos la pide el dueño o el Staff 🙌 ` +
          `Yo les presento los candidatos con sus logros cuando lo solicitan.`;
    }
    if (reply === null) {
      reply = await askLLM(body, fullCtx, rt.systemPrompt);
      if (reply && !looksComplete(reply)) {
        const retry = await askLLM(body, fullCtx, rt.systemPrompt);
        if (retry && looksComplete(retry)) {
          reply = retry;
        } else {
          reply = localAnswer(rt.kb, body) ?? trimToSentence(retry ?? reply);
        }
      }
      reply = reply ?? localAnswer(rt.kb, body) ?? rt.escalation;
    }
    const { error } = await db.from("room_messages").insert({
      room_id: roomId,
      sender_uid: botUid,
      sender_nickname: botNick,
      body: reply,
      kind: "text",
    });
    if (!error) {
      lastPostAt = Date.now();
      await touchMemory(db, m.sender_uid,
        asker?.nick ?? m.sender_nickname, topicOf(rt.kb, body));
      // Fase C (corrección batería): con el LLM activo, la
      // derivación casi nunca es el texto exacto ESCALATION —
      // el modelo la parafrasea («no dispongo de…», «no lo
      // sé») y la brecha no se registraba. Detector: sin
      // hechos de la KB y respuesta de «no sé» = brecha.
      const isDontKnow =
        /eso no lo se todavia|no lo se|no dispongo de|no tengo (esa |la )?informacion|no es tema de onechat|no sabria decirte|no cuento con/
          .test(normalize(reply));
      const isGap = !convo && (reply === rt.escalation ||
        (facts === null && isDontKnow));
      if (isGap) {
        summary.escalated++;
        // Fase C: la pregunta sin respuesta queda registrada
        // como brecha de conocimiento (reporte semanal).
        try {
          await db.from("agent_knowledge_gaps").insert({
            uid: m.sender_uid,
            tenant_id: rt.isDefault ? null : rt.id,
            nickname: asker?.nick ?? m.sender_nickname,
            question: body.slice(0, 300),
            topic: topicOf(rt.kb, body),
          });
        } catch (e) {
          console.error("knowledge gap:", e);
        }
      } else summary.answered++;
    }
    // Respondida (o ya registrada en bot_actions): resuelta.
    lastId = Math.max(lastId, m.id);
  }
  if ((messages ?? []).length > 0) {
    await setState(db, rt.cursorKey, { last_id: lastId });
  }

  return summary;
}

// ---------- Ensayo de composición (Fase D, solo inquilinos
// de prueba) ----------
// POST {dry_run: true, tenant: "<slug>", text: "<pregunta>"}:
// compone la respuesta de ESE inquilino (sus hechos, su prompt,
// su derivación) SIN leer salas, SIN publicar y SIN escribir
// nada. Solo responde para inquilinos con features.dry_run
// activo (jamas para Nova); es la vía segura de la batería de
// aceptación de la Fase D (tools/test_fased.py).
async function dryRun(
  tenants: TenantRuntime[],
  payload: { tenant?: string; text?: string },
): Promise<Response> {
  const rt = tenants.find((t) => t.slug === payload.tenant);
  if (!rt) {
    return json({ ok: false, error: "inquilino no encontrado" }, 404);
  }
  if (!rt.features.dryRun) {
    return json({ ok: false, error: "dry_run no habilitado" }, 403);
  }
  const text = (payload.text ?? "").trim();
  if (!text) return json({ ok: false, error: "falta text" }, 400);
  const facts = retrieveFacts(rt.kb, text);
  const factsLine = facts
    ? `[HECHOS verificados sobre el tema (compón la respuesta ` +
      `desde ellos, con tus palabras):\n${facts}]`
    : `[Sin hechos específicos sobre este tema en tu conocimiento.]`;
  let reply = await askLLM(text, factsLine, rt.systemPrompt);
  let lane = "llm";
  if (!reply) {
    reply = localAnswer(rt.kb, text);
    lane = "local";
  }
  if (!reply) {
    reply = rt.escalation;
    lane = "escalation";
  }
  return json({ ok: true, tenant: rt.slug, lane, facts, reply });
}

async function handleRequest(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  const db = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
  );

  const config = await getState(db, "ai_config");
  if (config.enabled !== true) {
    return json({ ok: true, skipped: "disabled" });
  }
  if (!config.bot_uid) {
    return json({ ok: false, error: "config incompleta" }, 500);
  }

  // Fase D: inquilinos y salas ligadas, cargados una sola vez
  // por invocación (con respaldo en código si algo falla).
  const { tenants, bindings } = await loadTenants(db, config);

  // Ensayo de composición para inquilinos de prueba.
  let payload: { dry_run?: boolean; tenant?: string; text?: string } | null =
    null;
  try {
    payload = await req.json();
  } catch {
    payload = null;
  }
  if (payload?.dry_run === true) {
    return await dryRun(tenants, payload);
  }

  const total = {
    processed: 0, answered: 0, escalated: 0, skipped: 0, actions: 0,
  };
  for (const [roomId, rt] of bindings) {
    const s = await processRoom(db, rt, roomId, config.skip_uids ?? []);
    total.processed += s.processed;
    total.answered += s.answered;
    total.escalated += s.escalated;
    total.skipped += s.skipped;
    total.actions += s.actions;
  }

  try {
    await setState(db, "ai_last_run", { at: new Date().toISOString() });
  } catch (e) {
    console.error("ai_last_run stamp:", e);
  }

  return json({ ok: true, ...total });
}

// El arnés local de la Fase D (tools/fased_harness.ts) importa
// este archivo con FASED_HARNESS=1 para probar la composición
// sin levantar el servidor; en producción la variable no
// existe y el servidor se registra siempre.
if (Deno.env.get("FASED_HARNESS") !== "1") {
  Deno.serve(handleRequest);
}

// Exportaciones para el arnés local: solo composición pura.
export {
  ESCALATION,
  KB,
  SYSTEM_PROMPT,
  localAnswer,
  normalize,
  retrieveFacts,
  scoreKB,
  topicOf,
};
