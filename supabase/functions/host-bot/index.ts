// ONEchat — host-bot (v1.31): el motor de UNO, el bot anfitrión.
//
// Lo invoca pg_cron cada 1 minuto (migración v1.31). En cada
// pasada, con el rol de servicio:
//  1) Lee mensajes nuevos de General y Ayuda desde su cursor
//     (bot_state) y avanza el cursor al final: idempotente,
//     ninguna respuesta se duplica entre pasadas.
//  2) Bienvenida: si un perfil de menos de 24 h escribe su
//     primer mensaje en esas salas, UNO lo saluda una sola vez
//     (registro en bot_greetings).
//  3) Comandos con «!»: !ayuda, !reglas, !salas, !cine, !app.
//     Cooldown de 1 min por usuario y registro en bot_actions.
//  4) Rompehielos en la General: solo si hubo actividad humana
//     en los últimos 30 min, silencio en los últimos 10 min,
//     entre 08:00 y 23:00 (hora del Pacífico), máximo 1 por
//     hora y nunca dos del bot seguidos.
//
// Límites duros: máximo 1 mensaje del bot por sala cada 5 min;
// UNO jamás se responde a sí mismo ni a las cuentas del equipo
// (skip_uids); si config.enabled = false, silencio total.
// UNO nunca sanciona ni modera. Sus mensajes pasan por Centinel
// como los de cualquiera (el trigger analiza también los suyos).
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

const ROOM_POST_GAP_MS = 5 * 60 * 1000;   // 1 mensaje del bot / 5 min / sala
const USER_CMD_COOLDOWN_MS = 60 * 1000;   // 1 comando atendido / min / usuario
const WELCOME_MAX_AGE_MS = 24 * 3600 * 1000;

// Banco de rompehielos (rotativo; se edita aquí y se redespliega,
// o desde docs/BOT-ANFITRION.md están las instrucciones).
const ICEBREAKERS = [
  "Pregunta seria para los que están por aquí: ¿qué canción no pueden dejar de escuchar últimamente? 🎵",
  "Rompehielos oficial: ¿cuál es la comida de tu país que todo el mundo debería probar una vez? 🌮",
  "¿Team verano o team invierno? Defiendan su respuesta 😄",
  "Si pudieran viajar mañana a cualquier parte, ¿a dónde se van? ✈️",
  "¿Qué serie o película le recomiendan a alguien que no sabe qué ver esta noche? 🎬",
  "Confiesen: ¿cuál era su nick en los chats de antes? 👀",
  "¿Cuál es el mejor consejo que les han dado en la vida? Los leo.",
  "Debate amistoso: ¿la pizza con piña sí o no? 🍕",
  "¿Qué talento inútil tienen? Yo empiezo: sé saludar en 30 salas a la vez 🤖",
  "¿Cuál fue el primer celular que tuvieron? El mío… mejor no pregunten 😅",
  "Si su vida tuviera una canción de fondo hoy, ¿cuál sería? 🎶",
  "¿Qué plan tienen para el fin de semana? Capaz sale algo en grupo 🙌",
  "Pregunta de la casa: ¿qué sala de ONEchat es su favorita y por qué? 🌎",
  "¿Café, té o mate? La sala decide ☕",
  "Cuéntenme algo bueno que les pasó esta semana, por chiquito que sea ✨",
  "¿Qué juego de la infancia debería volver? Aquí tenemos el Gato en los privados, por si acaso 😄",
  "Si pudieran cenar con cualquier persona, viva o histórica, ¿a quién invitan? 🍽️",
  "¿Madrugadores o nocturnos? La hora a la que aparecen ya dice mucho 🌙",
];

function commandReply(cmd: string, nick: string): string | null {
  switch (cmd) {
    case "!ayuda":
    case "!help":
      return `🤖 ¡Hola, ${nick}! Soy UNO, el bot anfitrión de ONEchat. ` +
        `Esto es lo que sé hacer:\n` +
        `!reglas — las normas de la casa\n` +
        `!salas — cómo están organizadas las 30 salas\n` +
        `!cine — películas gratis para ver juntos\n` +
        `!app — descargar la app para Android\n` +
        `Y si necesitas a una persona, el Staff atiende en la sala Ayuda. 🙌`;
    case "!reglas":
      return `📜 Las normas de ONEchat, en resumen: respeto siempre ` +
        `(nada de acoso, amenazas ni insultos); jamás compartas datos ` +
        `personales, tuyos o de otros; nada de spam ni enlaces raros; ` +
        `y quien tiene un rol lo usa para ayudar, no para abusar — ` +
        `si un moderador se pasa, puedes reportarlo y lo revisa el dueño. ` +
        `El código de conducta completo está en la app (Status). ` +
        `Y recuerda: el botón Reportar guarda la evidencia en el servidor. 🛡️`;
    case "!salas":
      return `🌎 Las 30 salas están en la pestaña Salas: la General, ` +
        `Ayuda (atendida por el Staff), 20 salas por país en Latino, ` +
        `Estados Unidos y Canadá, Europa, y las temáticas: Amistad, ` +
        `Encuentros, Debates, Pasiones y Hot (+18). Al entrar, la app ` +
        `abre sola la sala de tu país. ¡A explorar!`;
    case "!cine":
      return `🎬 Cine juntos: películas clásicas gratis para ver en ` +
        `privado con quien quieras, con la reproducción sincronizada. ` +
        `El catálogo libre tiene 15: Nosferatu, Metrópolis, El ` +
        `maquinista de La General, La noche de los muertos vivientes, ` +
        `Charada, Big Buck Bunny y más. Para abrir una sesión entra a ` +
        `un privado y toca el botón de Cine. Es una función Premium ` +
        `(el dueño y el Staff también pueden abrir sesiones).`;
    case "!app":
      return `📱 ONEchat ya tiene app para Android: descárgala gratis ` +
        `en https://getonechat.com/descargar.html (Android 7 o ` +
        `superior). En iPhone, por ahora entra desde Safari a ` +
        `getonechat.com y agrega el chat a tu pantalla de inicio. 🙌`;
    default:
      return null;
  }
}

function welcomeText(roomId: string, ayudaId: string, nick: string): string {
  if (roomId === ayudaId) {
    return `👋 ¡Hola, ${nick}! Soy UNO 🤖, el bot anfitrión. Esta es ` +
      `la sala Ayuda: aquí atiende el Staff de ONEchat. Cuéntanos qué ` +
      `necesitas y te ayudamos; si es algo de la app, quizás yo mismo ` +
      `te lo resuelvo: escribe !ayuda.`;
  }
  return `🎉 ¡Te damos la bienvenida a ONEchat, ${nick}! Soy UNO 🤖, ` +
    `el bot anfitrión. Esta es la sala General, donde conversa todo ` +
    `el mundo. Cuéntanos: ¿de qué país nos visitas? En la pestaña ` +
    `Salas hay una sala para tu país 🌎 Y si escribes !ayuda, te ` +
    `muestro lo que sé hacer.`;
}

function pacificHour(now: Date): number {
  const s = new Intl.DateTimeFormat("en-US", {
    timeZone: "America/Los_Angeles",
    hour: "numeric",
    hour12: false,
  }).format(now);
  return parseInt(s, 10) % 24;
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

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  const db = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
  );

  const config = await getState(db, "config");
  if (config.enabled !== true) {
    return json({ ok: true, skipped: "disabled" });
  }
  const botUid: string = config.bot_uid;
  const botNick: string = config.bot_nickname ?? "UNO";
  const roomIds: string[] = config.rooms ?? [];
  const generalId: string = config.general_room_id;
  const ayudaId: string = config.ayuda_room_id;
  const skip = new Set<string>([botUid, ...(config.skip_uids ?? [])]);
  if (!botUid || roomIds.length === 0) {
    return json({ ok: false, error: "config incompleta" }, 500);
  }

  const summary = { processed: 0, welcomed: 0, commands: 0, icebreaker: false };

  // Última vez que el bot publicó en cada sala (límite 5 min).
  const lastBotPost = new Map<string, number>();
  {
    const { data } = await db.from("room_messages")
      .select("room_id, created_at")
      .eq("sender_uid", botUid)
      .order("created_at", { ascending: false })
      .limit(50);
    for (const r of data ?? []) {
      if (!lastBotPost.has(r.room_id)) {
        lastBotPost.set(r.room_id, new Date(r.created_at).getTime());
      }
    }
  }
  const canPost = (roomId: string) => {
    const last = lastBotPost.get(roomId) ?? 0;
    return Date.now() - last >= ROOM_POST_GAP_MS;
  };
  const post = async (roomId: string, body: string) => {
    const { error } = await db.from("room_messages").insert({
      room_id: roomId,
      sender_uid: botUid,
      sender_nickname: botNick,
      body,
      kind: "text",
    });
    if (!error) lastBotPost.set(roomId, Date.now());
    return !error;
  };

  // ---------- Mensajes nuevos desde el cursor ----------
  const cursor = await getState(db, "cursor");
  let lastId = Number(cursor.last_id ?? 0);
  const { data: messages } = await db.from("room_messages")
    .select("id, room_id, sender_uid, sender_nickname, body, kind, created_at")
    .in("room_id", roomIds)
    .gt("id", lastId)
    .eq("kind", "text")
    .order("id", { ascending: true })
    .limit(100);

  for (const m of messages ?? []) {
    lastId = Math.max(lastId, m.id);
    summary.processed++;
    if (!m.sender_uid || skip.has(m.sender_uid)) continue;
    const nick = m.sender_nickname ?? "···";
    const body = (m.body ?? "").trim();

    // ----- Comandos -----
    if (body.startsWith("!")) {
      const cmd = body.split(/\s+/)[0].toLowerCase();
      const reply = commandReply(cmd, nick);
      if (reply && canPost(m.room_id)) {
        // Cooldown por usuario: ¿ya le respondí un comando hace <1 min?
        const since = new Date(Date.now() - USER_CMD_COOLDOWN_MS)
          .toISOString();
        const { data: recent } = await db.from("bot_actions")
          .select("id")
          .eq("kind", "command")
          .eq("uid", m.sender_uid)
          .gte("created_at", since)
          .limit(1);
        if (!recent || recent.length === 0) {
          // Idempotencia: registrar antes de publicar; si otra
          // pasada ya lo registró, no se duplica la respuesta.
          const { error: actErr } = await db.from("bot_actions").insert({
            kind: "command",
            ref_message_id: m.id,
            room_id: m.room_id,
            uid: m.sender_uid,
          });
          if (!actErr && await post(m.room_id, reply)) summary.commands++;
        }
      }
      continue;
    }

    // ----- Bienvenida (primer mensaje de un perfil nuevo) -----
    {
      const { data: prof } = await db.from("profiles")
        .select("created_at")
        .eq("uid", m.sender_uid)
        .maybeSingle();
      const ageOk = prof?.created_at &&
        Date.now() - new Date(prof.created_at).getTime() < WELCOME_MAX_AGE_MS;
      if (ageOk) {
        const { data: greeted } = await db.from("bot_greetings")
          .select("uid")
          .eq("uid", m.sender_uid)
          .maybeSingle();
        if (!greeted) {
          // ¿Es su primer mensaje en las salas de la Fase 1?
          const { count } = await db.from("room_messages")
            .select("id", { count: "exact", head: true })
            .in("room_id", roomIds)
            .eq("sender_uid", m.sender_uid)
            .lt("id", m.id);
          if ((count ?? 0) === 0 && canPost(m.room_id)) {
            const ok = await post(
              m.room_id,
              welcomeText(m.room_id, ayudaId, nick),
            );
            if (ok) {
              await db.from("bot_greetings").insert({
                uid: m.sender_uid,
                room_id: m.room_id,
              });
              await db.from("bot_actions").insert({
                kind: "welcome",
                ref_message_id: m.id,
                room_id: m.room_id,
                uid: m.sender_uid,
              });
              summary.welcomed++;
            }
          }
        }
      }
    }
  }
  if ((messages ?? []).length > 0) {
    await setState(db, "cursor", { last_id: lastId });
  }

  // ---------- Rompehielos en la General ----------
  try {
    const hour = pacificHour(new Date());
    if (hour >= 8 && hour < 23 && canPost(generalId)) {
      const ice = await getState(db, "icebreaker");
      const lastIce = ice.last_at ? new Date(ice.last_at).getTime() : 0;
      if (Date.now() - lastIce >= 3600 * 1000) {
        const since30 = new Date(Date.now() - 30 * 60 * 1000).toISOString();
        const { data: recentMsgs } = await db.from("room_messages")
          .select("sender_uid, created_at")
          .eq("room_id", generalId)
          .eq("kind", "text")
          .gte("created_at", since30)
          .order("created_at", { ascending: false })
          .limit(50);
        const rows = recentMsgs ?? [];
        const lastMsg = rows[0];
        const lastHuman = rows.find((r) => r.sender_uid !== botUid);
        const silenceOk = lastMsg &&
          Date.now() - new Date(lastMsg.created_at).getTime() >=
            10 * 60 * 1000;
        const lastIsHuman = lastMsg && lastMsg.sender_uid !== botUid &&
          !skip.has(lastMsg.sender_uid ?? "");
        if (lastHuman && silenceOk && lastIsHuman) {
          const idx = Number(ice.index ?? 0);
          const text = ICEBREAKERS[idx % ICEBREAKERS.length];
          if (await post(generalId, text)) {
            await setState(db, "icebreaker", {
              last_at: new Date().toISOString(),
              index: idx + 1,
            });
            await db.from("bot_actions").insert({
              kind: "icebreaker",
              room_id: generalId,
            });
            summary.icebreaker = true;
          }
        }
      }
    }
  } catch (e) {
    // El rompehielos nunca debe tumbar la pasada de comandos.
    console.error("icebreaker:", e);
  }

  // Sello de vida (v1.32): health-check lee esta clave para
  // saber si el motor está corriendo; si deja de sellar por
  // más de 3 minutos, el panel de servicios marca a UNO en
  // error. Nunca debe tumbar la pasada.
  try {
    await setState(db, "last_run", { at: new Date().toISOString() });
  } catch (e) {
    console.error("last_run stamp:", e);
  }

  return json({ ok: true, ...summary });
});
