#!/usr/bin/env python3
"""Driver de PRUEBA de Nova, la anfitriona IA (espejo de la Edge
Function supabase/functions/host-ai/index.ts).

La función real corre en Supabase invocada por pg_cron y guarda
su estado en bot_state (ai_config/ai_cursor) y bot_actions
(migración v1.39). Este driver replica la MISMA lógica, las
mismas constantes y la MISMA base de conocimiento contra la
base real, con el estado en un JSON local, publicando como
Nova con su sesión (.bot/nova_session.json): sirve para las
pruebas de punta a punta en la sala Ayuda antes/junto al
despliegue, igual que tools/host_bot_driver.py hizo con UNO.

Motor: respondedor local por palabras clave (el mismo de la
función cuando no hay secreto GROQ_API_KEY). Si la variable de
entorno GROQ_API_KEY existe, el driver usa Groq como la función.

Uso:
  python3 host_ai_driver.py pass    # una pasada
  python3 host_ai_driver.py reset   # cursor al último mensaje
"""
import json, os, re, subprocess, sys, time, unicodedata

BASE = "https://jsdyoqmgdkqlkucebjmt.supabase.co"
KEY = "sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-"
ROOT = os.path.expanduser("~/workspace/projects/onechat")
STATE_PATH = "/tmp/hostai_test_state.json"

BOT_UID = "843eb0a7-2918-4b2b-b74a-0d3d742d87af"
BOT_NICK = "Nova"
AYUDA = "a755b610-5c1f-4d35-92a5-0f9625962159"
UNO_UID = "f8b3165e-193a-41ad-b6eb-bc358691b780"
SKIP_UIDS = {BOT_UID, UNO_UID}

USER_COOLDOWN = 30
ROOM_GAP = 60
HOURLY_CAP = 20

# ---------- Base de conocimiento (espejo de host-ai/index.ts) ----------
KB = [
  (["cambiar nick", "cambio mi nick", "cambiar mi nick",
    "cambiar nickname", "cambiar el nick", "otro nick",
    "editar mi nick", "cambiar de nick", "cambio de nick"],
   "Para cambiar tu nick entra a tu Perfil y edítalo ahí ✏️ "
   "Debe tener de 3 a 20 caracteres (letras, números y guion "
   "bajo) y solo se puede cambiar una vez cada 7 días. Tus "
   "mensajes antiguos conservan el nick con el que los escribiste."),
  (["crear una sala", "crear sala", "hacer una sala",
    "nueva sala", "sala propia", "mi propia sala",
    "quiero una sala", "ser dueno de una sala",
    "ser dueño de una sala", "dueno de sala", "creo una sala",
    "crear mi sala", "abrir una sala"],
   "Las salas de ONEchat son las 30 oficiales de la plataforma; "
   "no se crean salas nuevas desde la app 🌎 Si quieres ser "
   "dueño/a de una sala (por ejemplo la de tu país), lo asigna "
   "el dueño de la plataforma: pídelo aquí en Ayuda y el Staff "
   "lo gestiona. Como dueño podrás nombrar moderadores de tu sala."),
  (["salas hay", "cuantas salas", "lista de salas",
    "que salas", "qué salas", "organizacion de salas",
    "organización de salas"],
   "Hay 30 salas 🌎: la General (la de entrada), esta de Ayuda, "
   "20 por país en Latino, Estados Unidos y Canadá, Europa, y "
   "las temáticas: Amistad, Encuentros, Debates, Pasiones y "
   "Hot (+18). Están todas en la pestaña Salas, agrupadas por sección."),
  (["logro", "logros", "icono", "iconos", "insignia",
    "medalla", "pionero"],
   "Los logros son iconos que se desbloquean solos al cumplir "
   "hitos en ONEchat: hay 18, en 6 series 🏆 Los ves en tu "
   "Perfil, en «Mis logros»: toca un icono para ver su nombre, "
   "descripción y tu progreso. El primero es Miembro Pionero, "
   "para los perfiles creados durante el Early."),
  (["reportar", "reporte", "denunciar", "denuncia", "reporto",
    "report", "denunci"],
   "Para reportar tienes tres caminos: el botón de bandera en "
   "la barra de la sala, el botón «Reportar» en tu Perfil, o "
   "«Reportar» en la ficha del usuario 🚩 Hay reportes de error, "
   "de usuario y de abuso de poder. No necesitas capturas: al "
   "enviar, el servidor adjunta solo la evidencia (los últimos "
   "mensajes de la sala)."),
  (["bloquear", "bloqueo", "no quiero ver a", "silenciar a"],
   "En la ficha de cada usuario tienes las opciones de bloquear "
   "y de reportar. Si lo bloqueas, dejan de verse entre ustedes "
   "y nadie le avisa. Y si la cosa es grave, mejor reporta: el "
   "Staff revisa con la evidencia del servidor. 🛡️"),
  (["privado grupal", "grupo en privado", "grupo de privado",
    "invitar a un privado", "sumar gente", "grupo con amigos",
    "conversacion grupal", "conversación grupal"],
   "Un privado 1:1 se puede convertir en grupo: dentro del "
   "privado, el botón de invitar suma personas (hasta 12 en "
   "total) 👥 Solo entra quien es miembro del grupo, y el "
   "creador puede ponerle nombre y retirar miembros."),
  (["privado", "mensaje directo", "dm", "hablar en privado",
    "mandar un privado", "escribir en privado"],
   "Los privados están en la pestaña Privados: toca a un "
   "usuario para abrir su conversación 1:1 💬 En los mensajes "
   "puedes reaccionar con 👍 ❤️ 😂 😮 😢 😡 manteniendo "
   "presionado el mensaje."),
  (["descargar la app", "descargar app", "la aplicacion",
    "la aplicación", "android", "apk", "instalar la app",
    "iphone", "ios", "descarg", "bajar la app",
    "app en mi celular", "instalar onechat"],
   "La app para Android se descarga gratis en "
   "https://getonechat.com/descargar.html (Android 7 o "
   "superior) 📱 En iPhone, por ahora entra desde Safari a "
   "https://getonechat.com y agrega el chat a tu pantalla de inicio. "
   "Si tu APK es muy antigua, la app te pedirá actualizar antes de entrar."),
  (["desde la web", "sin instalar", "en el navegador",
    "pagina web", "página web", "entrar por web", "en la compu",
    "en el computador", "en pc"],
   "Puedes entrar sin instalar nada: desde el navegador ve a "
   "https://getonechat.com y abre el chat (queda en "
   "https://getonechat.com/chat/) 💻 La web siempre corre la última versión."),
  (["cine", "pelicula", "película", "ver una peli", "pelis juntos"],
   "Cine juntos 🎬: en un privado, el botón de Cine abre una "
   "sesión para ver películas clásicas gratis con la "
   "reproducción sincronizada (hay 15 títulos libres). Es una "
   "función Premium; el dueño y el Staff también pueden abrir sesiones."),
  (["reglas", "normas", "codigo de conducta",
    "código de conducta", "que no se puede", "qué no se puede"],
   "Las normas en resumen 📜: respeto siempre (nada de acoso, "
   "amenazas ni insultos); jamás compartas datos personales, "
   "tuyos o de otros; nada de spam ni enlaces raros. El código "
   "de conducta completo se lee en la app (pestaña Status). "
   "Y el botón Reportar guarda la evidencia en el servidor."),
  (["eres un bot", "eres bot", "eres humana", "eres humano",
    "eres una persona", "eres real", "que eres", "qué eres",
    "quien eres", "quién eres", "eres ia", "eres una ia",
    "inteligencia artificial"],
   "Soy Nova 🤖, la asistente con inteligencia artificial de "
   "ONEchat: no soy una persona. Atiendo esta sala Ayuda "
   "respondiendo dudas sobre la app. Si necesitas a un humano, "
   "el Staff atiende aquí mismo: deja tu mensaje y te responden."),
  (["staff", "moderador", "administrador", "un humano",
    "una persona del equipo", "hablar con el staff", "soporte"],
   "El Staff atiende en esta misma sala Ayuda 🙌 Deja tu "
   "mensaje con el detalle de lo que necesitas y te responden "
   "en cuanto estén. Si es por la conducta de un usuario, usa "
   "mejor el botón Reportar: adjunta la evidencia sola."),
  (["premium", "pagar", "precio", "cuesta", "suscripcion",
    "suscripción", "cuanto vale", "cuánto vale"],
   "ONEchat está en acceso anticipado (Early) y Premium aún "
   "no está a la venta: por ahora se usa gratis. Cuando se "
   "anuncie algo, se dirá dentro de la app. No te puedo "
   "prometer fechas ni precios. 🙌"),
  (["contrasena", "contraseña", "clave", "olvide mi",
    "olvidé mi", "no puedo entrar", "recuperar mi cuenta",
    "perdi mi cuenta", "perdí mi cuenta"],
   "Si tu cuenta es con correo, en la pantalla de ingreso "
   "tienes la opción de recuperar la contraseña 🔑 Si entras "
   "como invitado no hay contraseña: tu nick se reserva por tu "
   "actividad reciente. Si el problema sigue, deja el detalle "
   "aquí y el Staff te ayuda."),
  (["nick ocupado", "nick tomado", "ya existe mi nick",
    "no me deja usar", "invitado no puede", "elegir nick"],
   "Si un nick pertenece a una cuenta registrada, no se puede "
   "usar como invitado: es la protección de su dueño 🔒 Prueba "
   "con una variante. Los nicks de invitado se liberan tras un "
   "tiempo sin actividad."),
  (["zumbido", "zumbar", "buzz"],
   "El Zumbido es el llamado de atención clásico de los chats "
   "😄 Está en los privados, para hacer notar tu mensaje a la "
   "otra persona. Úsalo con moderación, que se siente."),
  (["gato", "tres en raya", "jugar al gato", "juego del gato"],
   "El Gato (tres en raya) se juega en los privados 🐱 Abre un "
   "privado con tu contacto y toca el botón del juego para retarlo."),
  (["eliminar mi cuenta", "borrar mi cuenta",
    "cerrar mi cuenta", "dar de baja", "eliminar cuenta"],
   "Puedes eliminar tu cuenta desde tu Perfil (si es cuenta "
   "registrada te pedirá tu contraseña) y también desde la "
   "página web de eliminación de ONEchat. Al borrarla se va "
   "todo tu contenido; piénsalo bien antes. Si tienes dudas, "
   "el Staff te orienta aquí."),
  (["reaccion", "reacción", "reaccionar", "emoji en mensaje"],
   "Para reaccionar a un mensaje de un privado, mantén "
   "presionado el mensaje y elige: 👍 ❤️ 😂 😮 😢 😡 Tocar la "
   "misma reacción de nuevo la quita, y tocar otra la cambia. "
   "Por ahora las reacciones son solo en los privados, no en las salas."),
]

ESCALATION = (
  "Eso no lo sé todavía 🤖 y prefiero no inventarte una respuesta. "
  "Déjalo aquí en Ayuda: el Staff (personas) atiende esta sala y te "
  "responde en cuanto esté. Si es por un usuario, el botón Reportar "
  "adjunta la evidencia sola.")

QUESTION_START = re.compile(
  r"^(como|que|cual|cuales|donde|cuando|cuanto|cuanta|quien|"
  r"quienes|por que|porque|puedo|se puede|hay|existe|"
  r"alguien sabe|ayuda|no puedo|no se|no entiendo|no funciona|"
  r"necesito)\b")


def norm(s):
    return "".join(c for c in unicodedata.normalize("NFD", s.lower())
                   if unicodedata.category(c) != "Mn")


def is_question(body):
    t = norm(body).strip()
    if "?" in t:
        return True
    if re.search(r"\bnova\b", t):
        return True
    return bool(QUESTION_START.match(t))


def local_answer(body):
    t = " " + norm(body) + " "
    best, best_score = None, 0
    for keys, answer in KB:
        score = sum(max(2, len(k.split())) for k in keys
                    if norm(k) in t)
        if score > best_score:
            best, best_score = answer, score
    return best if best_score >= 2 else None


def call(method, path, auth="", body=None, prefer=None):
    cmd = ["curl", "-s", "-X", method, BASE + path,
           "-H", "apikey: " + KEY, "-w", "\n%{http_code}"]
    if auth:
        cmd += ["-H", "Authorization: Bearer " + auth]
    if prefer:
        cmd += ["-H", "Prefer: " + prefer]
    if body is not None:
        cmd += ["-H", "Content-Type: application/json",
                "-d", json.dumps(body)]
    out = subprocess.run(cmd, capture_output=True, text=True).stdout
    raw, _, code = out.rpartition("\n")
    try:
        parsed = json.loads(raw) if raw else None
    except Exception:
        parsed = raw
    return int(code), parsed


def nova_auth():
    s = json.load(open(os.path.join(ROOT, ".bot/nova_session.json")))
    code, r = call("POST", "/auth/v1/token?grant_type=refresh_token",
                   body={"refresh_token": s["refresh_token"]})
    if code != 200:
        raise SystemExit("refresh de Nova falló: %s %s" % (code, r))
    json.dump({"refresh_token": r["refresh_token"], "uid": s["uid"]},
              open(os.path.join(ROOT, ".bot/nova_session.json"), "w"))
    return r["access_token"]


def load_state():
    if os.path.exists(STATE_PATH):
        return json.load(open(STATE_PATH))
    return {"last_id": None, "last_post_at": 0,
            "last_answer_by_uid": {}, "hour": []}


def save_state(st):
    json.dump(st, open(STATE_PATH, "w"), indent=1)


def now():
    return time.time()


def post(auth, st, text):
    call("POST", "/rest/v1/room_members", auth=auth,
         body={"room_id": AYUDA, "uid": BOT_UID},
         prefer="resolution=ignore-duplicates,return=minimal")
    code, r = call("POST", "/rest/v1/room_messages", auth=auth, body={
        "room_id": AYUDA, "sender_uid": BOT_UID,
        "sender_nickname": BOT_NICK, "body": text,
    }, prefer="return=minimal")
    if code in (200, 201):
        st["last_post_at"] = now()
        print("Nova >> %s" % text[:110].replace("\n", " "))
        return True
    print("ERROR publicando (%s): %s" % (code, r))
    return False


def do_pass():
    auth = nova_auth()
    st = load_state()
    if st["last_id"] is None:
        _, rows = call("GET", "/rest/v1/room_messages?select=id"
                       "&order=id.desc&limit=1", auth=auth)
        st["last_id"] = rows[0]["id"] if rows else 0
        save_state(st)
        print("Cursor inicializado en", st["last_id"])
        return
    _, msgs = call(
        "GET", "/rest/v1/room_messages?select=id,room_id,sender_uid,"
        "sender_nickname,body,kind,created_at&room_id=eq." + AYUDA +
        "&id=gt.%d&kind=eq.text&order=id.asc&limit=50" % st["last_id"],
        auth=auth)
    answered = escalated = skipped = 0
    for m in msgs or []:
        st["last_id"] = max(st["last_id"], m["id"])
        uid = m.get("sender_uid")
        if not uid or uid in SKIP_UIDS:
            continue
        body = (m.get("body") or "").strip()
        if not body or body.startswith("!"):
            continue
        if not is_question(body):
            continue
        if now() - st["last_post_at"] < ROOM_GAP:
            skipped += 1
            print("  (omitida #%d: tope de sala 1/min)" % m["id"])
            continue
        st["hour"] = [t for t in st["hour"] if now() - t < 3600]
        if len(st["hour"]) >= HOURLY_CAP:
            skipped += 1
            print("  (omitida #%d: tope horario)" % m["id"])
            continue
        if now() - st["last_answer_by_uid"].get(uid, 0) < USER_COOLDOWN:
            skipped += 1
            print("  (omitida #%d: enfriamiento de usuario 30 s)"
                  % m["id"])
            continue
        reply = local_answer(body) or ESCALATION
        if post(auth, st, reply):
            st["last_answer_by_uid"][uid] = now()
            st["hour"].append(now())
            if reply == ESCALATION:
                escalated += 1
            else:
                answered += 1
    save_state(st)
    print("Pasada: %d mensajes, %d respuestas, %d derivaciones, "
          "%d omitidas" % (len(msgs or []), answered, escalated, skipped))


def reset():
    auth = nova_auth()
    _, rows = call("GET", "/rest/v1/room_messages?select=id"
                   "&order=id.desc&limit=1", auth=auth)
    st = load_state()
    st["last_id"] = rows[0]["id"] if rows else 0
    save_state(st)
    print("Cursor reiniciado en", st["last_id"])


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "pass":
        do_pass()
    elif cmd == "reset":
        reset()
    else:
        raise SystemExit(__doc__)
