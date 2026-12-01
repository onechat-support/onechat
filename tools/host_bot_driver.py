#!/usr/bin/env python3
"""Driver de PRUEBA del bot anfitrión UNO (espejo de la Edge
Function supabase/functions/host-bot/index.ts).

La función real corre en Supabase invocada por pg_cron y guarda
su estado en bot_state/bot_greetings/bot_actions (migración
v1.31). Este driver replica la MISMA lógica y las mismas
constantes contra la base real, con el estado en un JSON local,
para validar el comportamiento (bienvenida única, comandos,
límites, rompehielos, apagado) antes del despliegue.

Publica como UNO usando su sesión (.bot/session.json), así que
todo pasa por RLS como un usuario más.

Uso:
  python3 host_bot_driver.py pass            # una pasada normal
  python3 host_bot_driver.py ice <room_id>   # evalúa rompehielos en esa sala
  python3 host_bot_driver.py enable|disable  # interruptor (estado local)
  python3 host_bot_driver.py reset           # borra el estado local
"""
import json, os, subprocess, sys, time

BASE = "https://jsdyoqmgdkqlkucebjmt.supabase.co"
KEY = "sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-"
ROOT = os.path.expanduser("~/workspace/projects/onechat")
STATE_PATH = "/tmp/hostbot_test_state.json"

BOT_UID = "f8b3165e-193a-41ad-b6eb-bc358691b780"
BOT_NICK = "UNO"
GENERAL = "114ce777-8169-45dc-8697-97af3571aadc"
AYUDA = "a755b610-5c1f-4d35-92a5-0f9625962159"
ROOMS = [GENERAL, AYUDA]
SKIP_UIDS = {BOT_UID, "3d25d09a-e1b8-4462-9e89-ef3fc2b8c9b3"}

ROOM_GAP = 5 * 60
CMD_COOLDOWN = 60
WELCOME_MAX_AGE = 24 * 3600

ICEBREAKERS = [
    "Pregunta seria para los que están por aquí: ¿qué canción no pueden dejar de escuchar últimamente? 🎵",
    "Rompehielos oficial: ¿cuál es la comida de tu país que todo el mundo debería probar una vez? 🌮",
]

def call(method, path, auth="", body=None, prefer=None, count=False):
    cmd = ["curl", "-s", "-X", method, BASE + path,
           "-H", "apikey: " + KEY, "-w", "\n%{http_code}"]
    if auth:
        cmd += ["-H", "Authorization: Bearer " + auth]
    if prefer:
        cmd += ["-H", "Prefer: " + prefer]
    if count:
        cmd += ["-H", "Prefer: count=exact"]
        cmd += ["-I"] if method == "HEAD" else []
    if body is not None:
        cmd += ["-H", "Content-Type: application/json", "-d", json.dumps(body)]
    out = subprocess.run(cmd, capture_output=True, text=True).stdout
    raw, _, code = out.rpartition("\n")
    try:
        parsed = json.loads(raw) if raw else None
    except Exception:
        parsed = raw
    return int(code), parsed

def uno_auth():
    s = json.load(open(os.path.join(ROOT, ".bot/session.json")))
    code, r = call("POST", "/auth/v1/token?grant_type=refresh_token",
                   body={"refresh_token": s["refresh_token"]})
    if code != 200:
        raise SystemExit("refresh de UNO falló: %s %s" % (code, r))
    json.dump({"refresh_token": r["refresh_token"], "uid": s["uid"]},
              open(os.path.join(ROOT, ".bot/session.json"), "w"))
    return r["access_token"]

def load_state():
    if os.path.exists(STATE_PATH):
        return json.load(open(STATE_PATH))
    return {"enabled": True, "last_id": None, "greeted": [],
            "actions": [], "last_bot_post": {}, "ice": {"last_at": 0, "index": 0}}

def save_state(st):
    json.dump(st, open(STATE_PATH, "w"), indent=1)

def now():
    return time.time()

def can_post(st, room):
    return now() - st["last_bot_post"].get(room, 0) >= ROOM_GAP

def post(auth, st, room, text):
    call("POST", "/rest/v1/room_members", auth=auth,
         body={"room_id": room, "uid": BOT_UID},
         prefer="resolution=ignore-duplicates,return=minimal")
    code, r = call("POST", "/rest/v1/room_messages", auth=auth, body={
        "room_id": room, "sender_uid": BOT_UID,
        "sender_nickname": BOT_NICK, "body": text,
    }, prefer="return=minimal")
    if code in (200, 201):
        st["last_bot_post"][room] = now()
        print("UNO >> [%s] %s" % (room[:8], text[:90].replace("\n", " ")))
        return True
    print("ERROR publicando (%s): %s" % (code, r))
    return False

def command_reply(cmd, nick):
    if cmd in ("!ayuda", "!help"):
        return (f"🤖 ¡Hola, {nick}! Soy UNO, el bot anfitrión de ONEchat. "
                "Esto es lo que sé hacer:\n"
                "!reglas — las normas de la casa\n"
                "!salas — cómo están organizadas las 30 salas\n"
                "!cine — películas gratis para ver juntos\n"
                "!app — descargar la app para Android\n"
                "Y si necesitas a una persona, el Staff atiende en la sala Ayuda. 🙌")
    if cmd == "!reglas":
        return ("📜 Las normas de ONEchat, en resumen: respeto siempre "
                "(nada de acoso, amenazas ni insultos); jamás compartas datos "
                "personales, tuyos o de otros; nada de spam ni enlaces raros; "
                "y quien tiene un rol lo usa para ayudar, no para abusar — "
                "si un moderador se pasa, puedes reportarlo y lo revisa el dueño. "
                "El código de conducta completo está en la app (Status). "
                "Y recuerda: el botón Reportar guarda la evidencia en el servidor. 🛡️")
    if cmd == "!salas":
        return ("🌎 Las 30 salas están en la pestaña Salas: la General, "
                "Ayuda (atendida por el Staff), 20 salas por país en Latino, "
                "Estados Unidos y Canadá, Europa, y las temáticas: Amistad, "
                "Encuentros, Debates, Pasiones y Hot (+18). Al entrar, la app "
                "abre sola la sala de tu país. ¡A explorar!")
    if cmd == "!cine":
        return ("🎬 Cine juntos: películas clásicas gratis para ver en "
                "privado con quien quieras, con la reproducción sincronizada. "
                "El catálogo libre tiene 15: Nosferatu, Metrópolis, El "
                "maquinista de La General, La noche de los muertos vivientes, "
                "Charada, Big Buck Bunny y más. Para abrir una sesión entra a "
                "un privado y toca el botón de Cine. Es una función Premium "
                "(el dueño y el Staff también pueden abrir sesiones).")
    if cmd == "!app":
        return ("📱 ONEchat ya tiene app para Android: descárgala gratis "
                "en https://getonechat.com/descargar.html (Android 7 o "
                "superior). En iPhone, por ahora entra desde Safari a "
                "getonechat.com y agrega el chat a tu pantalla de inicio. 🙌")
    return None

def welcome_text(room, nick):
    if room == AYUDA:
        return (f"👋 ¡Hola, {nick}! Soy UNO 🤖, el bot anfitrión. Esta es "
                "la sala Ayuda: aquí atiende el Staff de ONEchat. Cuéntanos qué "
                "necesitas y te ayudamos; si es algo de la app, quizás yo mismo "
                "te lo resuelvo: escribe !ayuda.")
    return (f"🎉 ¡Te damos la bienvenida a ONEchat, {nick}! Soy UNO 🤖, "
            "el bot anfitrión. Esta es la sala General, donde conversa todo "
            "el mundo. Cuéntanos: ¿de qué país nos visitas? En la pestaña "
            "Salas hay una sala para tu país 🌎 Y si escribes !ayuda, te "
            "muestro lo que sé hacer.")

def run_pass(auth, st):
    if not st["enabled"]:
        print("pasada: bot deshabilitado, silencio total")
        return
    if st["last_id"] is None:
        code, rows = call("GET", "/rest/v1/room_messages?select=id&order=id.desc&limit=1",
                          auth=auth)
        st["last_id"] = rows[0]["id"] if rows else 0
        print("cursor inicializado en", st["last_id"])
        return
    q = ("/rest/v1/room_messages?select=id,room_id,sender_uid,sender_nickname,body,kind,created_at"
         "&room_id=in.(%s,%s)&id=gt.%d&kind=eq.text&order=id.asc&limit=100"
         % (GENERAL, AYUDA, st["last_id"]))
    code, msgs = call("GET", q, auth=auth)
    if code != 200:
        raise SystemExit("fetch falló: %s %s" % (code, msgs))
    print("pasada: %d mensajes nuevos" % len(msgs))
    for m in msgs:
        st["last_id"] = max(st["last_id"], m["id"])
        uid = m.get("sender_uid")
        if not uid or uid in SKIP_UIDS:
            continue
        nick = m.get("sender_nickname") or "···"
        body = (m.get("body") or "").strip()
        if body.startswith("!"):
            cmd = body.split()[0].lower()
            reply = command_reply(cmd, nick)
            if reply and can_post(st, m["room_id"]):
                recent = [a for a in st["actions"]
                          if a["kind"] == "command" and a["uid"] == uid
                          and now() - a["at"] < CMD_COOLDOWN]
                dup = [a for a in st["actions"] if a.get("ref") == m["id"]]
                if not recent and not dup:
                    st["actions"].append({"kind": "command", "ref": m["id"],
                                          "uid": uid, "at": now()})
                    post(auth, st, m["room_id"], reply)
            continue
        # Bienvenida
        code, prof = call("GET", "/rest/v1/profiles?select=created_at&uid=eq." + uid,
                          auth=auth)
        created = prof[0]["created_at"] if prof else None
        if created:
            age = now() - _ts(created)
            if age < WELCOME_MAX_AGE and uid not in st["greeted"]:
                code, cnt = call("GET",
                    "/rest/v1/room_messages?select=id&room_id=in.(%s,%s)&sender_uid=eq.%s&id=lt.%d"
                    % (GENERAL, AYUDA, uid, m["id"]), auth=auth)
                if code == 200 and len(cnt) == 0 and can_post(st, m["room_id"]):
                    if post(auth, st, m["room_id"], welcome_text(m["room_id"], nick)):
                        st["greeted"].append(uid)
                        st["actions"].append({"kind": "welcome", "ref": m["id"],
                                              "uid": uid, "at": now()})

def _ts(iso):
    import datetime
    return datetime.datetime.fromisoformat(iso.replace("Z", "+00:00")).timestamp()

def run_ice(auth, st, room):
    if not st["enabled"]:
        print("rompehielos: bot deshabilitado")
        return
    if now() - st["ice"]["last_at"] < 3600:
        print("rompehielos: aún no pasa 1 h desde el último")
        return
    since = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now() - 1800))
    code, rows = call("GET",
        "/rest/v1/room_messages?select=sender_uid,created_at&room_id=eq.%s&kind=eq.text&created_at=gte.%s&order=created_at.desc&limit=50"
        % (room, since), auth=auth)
    if code != 200 or not rows:
        print("rompehielos: sin actividad en 30 min", code)
        return
    last = rows[0]
    last_human = next((r for r in rows if r["sender_uid"] != BOT_UID), None)
    silence = now() - _ts(last["created_at"]) >= 600
    last_is_human = last["sender_uid"] != BOT_UID and last["sender_uid"] not in SKIP_UIDS
    print("rompehielos: lastHuman=%s silencio=%s ultimoEsHumano=%s"
          % (bool(last_human), silence, last_is_human))
    if last_human and silence and last_is_human and can_post(st, room):
        idx = st["ice"]["index"]
        if post(auth, st, room, ICEBREAKERS[idx % len(ICEBREAKERS)]):
            st["ice"] = {"last_at": now(), "index": idx + 1}

if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "pass"
    st = load_state()
    if cmd == "reset":
        if os.path.exists(STATE_PATH):
            os.remove(STATE_PATH)
        print("estado borrado")
        sys.exit(0)
    if cmd in ("enable", "disable"):
        st["enabled"] = cmd == "enable"
        save_state(st)
        print("enabled =", st["enabled"])
        sys.exit(0)
    auth = uno_auth()
    if cmd == "pass":
        run_pass(auth, st)
    elif cmd == "ice":
        run_ice(auth, st, sys.argv[2])
    save_state(st)
