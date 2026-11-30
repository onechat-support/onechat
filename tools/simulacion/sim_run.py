import asyncio, json, subprocess, sys
import websockets

BASE = "https://jsdyoqmgdkqlkucebjmt.supabase.co"
WS = "wss://jsdyoqmgdkqlkucebjmt.supabase.co/realtime/v1/websocket?apikey=sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-&vsn=1.0.0"
KEY = "sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-"
st = json.load(open("/tmp/sim_state.json"))
ROOM = st["room_id"]; P = st["people"]
TOPIC = f"realtime:room-presence-{ROOM}"

def post(nick, text):
    p = P[nick]
    cmd = ["curl", "-s", "-X", "POST", BASE + "/rest/v1/room_messages",
           "-H", f"apikey: {KEY}", "-H", f"Authorization: Bearer {p['token']}",
           "-H", "Content-Type: application/json", "-H", "Prefer: return=minimal",
           "-d", json.dumps({"room_id": ROOM, "sender_uid": p["uid"],
                             "sender_nickname": nick, "body": text})]
    out = subprocess.run(cmd, capture_output=True, text=True).stdout
    print("OK" if out == "" else f"RESP {out[:80]}", "|", nick, "->", text[:40], flush=True)

async def persona_session(nick, hold):
    p = P[nick]
    async with websockets.connect(WS) as ws:
        join = {"topic": TOPIC, "event": "phx_join",
                "payload": {"config": {"presence": {"key": p["uid"]},
                                       "broadcast": {"ack": False, "self": False},
                                       "postgres_changes": []},
                            "access_token": p["token"]},
                "ref": "1", "join_ref": "1"}
        await ws.send(json.dumps(join))
        async def heartbeat():
            n = 100
            while True:
                await asyncio.sleep(25)
                n += 1
                try:
                    await ws.send(json.dumps({"topic": "phoenix", "event": "heartbeat",
                                              "payload": {}, "ref": str(n)}))
                except Exception:
                    return
        hb = asyncio.create_task(heartbeat())
        # esperar confirmación del join y trackear presencia
        try:
            for _ in range(6):
                msg = await asyncio.wait_for(ws.recv(), timeout=8)
                d = json.loads(msg)
                if d.get("event") == "phx_reply" and d.get("payload", {}).get("status") == "ok":
                    break
        except Exception as e:
            print("aviso join", nick, e, flush=True)
        track = {"topic": TOPIC, "event": "presence",
                 "payload": {"event": "track",
                             "payload": {"uid": p["uid"], "nickname": nick,
                                         "nickname_color": st.get("colors", {}).get(nick, "#00C2A8")}},
                 "ref": "2"}
        await ws.send(json.dumps(track))
        print("PRESENCIA OK:", nick, flush=True)
        await asyncio.sleep(hold)
        hb.cancel()

SCRIPT = [
    ("DiegoCL",   "Wena cabrooos, alguien despierto a esta hora?", 3),
    ("Vale.Rojas","yo recien entrando, primera vez aca", 6),
    ("DiegoCL",   "weeena vale, bienvenida jsjsjs", 5),
    ("Luna_22",   "holaaa, yo llegue ayer y ya me quede pegada con esto", 6),
    ("Matias_Ar", "buenas desde argentina, se escucha bien por aca", 6),
    ("Vale.Rojas","nose bien como funciona, es como los chats de antes o no?", 6),
    ("Luna_22",   "igual, salas por paises, privados, susurros, todo", 5),
    ("DiegoCL",   "y zumbidos po, como el msn jsjsjsjs", 5),
    ("Luna_22",   "a mi me mandaron uno y salte de la silla JAJAJAJA", 6),
    ("Matias_Ar", "ksjdkdndk yo quiero mandar el primero", 5),
    ("Vale.Rojas","ya pero no a mi que estoy recien llegada jajaja", 5),
    ("Matias_Ar", "alguien se anima a un gato? necesito revancha de ayer", 7),
    ("DiegoCL",   "dale yo te juego, pero aviso que no pierdo nunca", 5),
    ("Luna_22",   "mentiroso, ayer perdiste dos veces jsjsjs", 5),
    ("Vale.Rojas","yo miro y aprendo, despues me animo", 5),
    ("DiegoCL",   "y despues vemos una peli en cine juntos, hay catalogo gratis", 7),
    ("Luna_22",   "esa parte me encanta, se ve sincronizada con todos", 5),
    ("Matias_Ar", "listo, gato ahora y peli despues, plan cerrado", 4),
]

async def main():
    total_hold = 35 + sum(d for _, _, d in SCRIPT) + 25
    tasks = [asyncio.create_task(persona_session(n, total_hold)) for n in P]
    await asyncio.sleep(35)
    for nick, text, delay in SCRIPT:
        post(nick, text)
        await asyncio.sleep(delay)
    print("CONVERSACIÓN TERMINADA, presencia sigue unos segundos", flush=True)
    await asyncio.gather(*tasks, return_exceptions=True)
    print("SIMULACIÓN 2 COMPLETA", flush=True)

asyncio.run(main())
