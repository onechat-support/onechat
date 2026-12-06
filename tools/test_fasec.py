#!/usr/bin/env python3
"""Batería en vivo de la Fase C de Nova (2026-12-05).

Fase 1 (sin fixtures):
  - Siembra de temas en Colombia y Europa (Ingeniería).
  C1) PruebaZeth (sin autoridad) pide resumen de Colombia:
      debe caer al flujo de revisión con folio, SIN resumen.
  C2) Pregunta sin respuesta (modo oscuro / capital de Francia):
      debe derivar al Staff y quedar como brecha registrada.
  C3) PruebaZeth pide el reporte de brechas: negativa (es del
      dueño y el Staff).
  C7) Prueba cruzada de memoria (defecto cazado por Mario):
      Ingeniería pregunta por el zumbido; PruebaZeth pregunta
      «¿de qué estábamos hablando tú y yo?» y Nova NO debe
      atribuirle el tema de Ingeniería.
  C8) Regresión: pregunta normal de la KB.

Fase 2 (con fixtures SQL temporales ya aplicados: Europa con
owner_uid = PruebaZeth e Ingeniería con global_role = staff):
  C4) PruebaZeth pide resumen de Europa (su sala): resumen OK.
  C5) PruebaZeth pide resumen de Colombia: revisión, sin resumen.
  C6) Ingeniería (staff) pide resumen de Colombia: resumen OK;
      y el reporte de brechas lista la pregunta de C2.

Uso: python3 tools/test_fasec.py 1|2
"""
import json
import os
import subprocess
import sys
import time

BASE = "https://jsdyoqmgdkqlkucebjmt.supabase.co"
KEY = "sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ALPHA = os.path.join(ROOT, ".alpha", "session.json")
ING = os.path.join(ROOT, ".bot", "ingenieria_session.json")
ING_UID = "a6b09145-d761-49d6-9db5-3df586c36f6f"
NOVA_UID = "843eb0a7-2918-4b2b-b74a-0d3d742d87af"
AYUDA_ID = "a755b610-5c1f-4d35-92a5-0f9625962159"

RESULTS = []


def report(name, ok, detail=""):
    RESULTS.append((name, ok, detail))
    print(f"[{'OK' if ok else 'FALLA'}] {name} {detail}")


def call(method, path, token=None, body=None, prefer=None):
    cmd = ["curl", "-s", "-X", method, BASE + path,
           "-H", f"apikey: {KEY}", "-w", "\n%{http_code}"]
    if token:
        cmd += ["-H", f"Authorization: Bearer {token}"]
    if prefer:
        cmd += ["-H", f"Prefer: {prefer}"]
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


def refresh(path):
    with open(path) as f:
        s = json.load(f)
    code, r = call("POST", "/auth/v1/token?grant_type=refresh_token",
                   body={"refresh_token": s["refresh_token"]})
    if code != 200:
        raise SystemExit(f"Renovación falló ({code}): {r}")
    with open(path, "w") as f:
        json.dump({"refresh_token": r["refresh_token"],
                   "access_token": r["access_token"],
                   "uid": r["user"]["id"]}, f)
    os.chmod(path, 0o600)
    return r["access_token"], r["user"]["id"]


def post_room(token, uid, nick, room_id, text):
    code, r = call("POST", "/rest/v1/room_messages", token=token, body={
        "room_id": room_id, "sender_uid": uid, "body": text,
        "sender_nickname": nick,
    }, prefer="return=representation")
    if code not in (200, 201) or not r:
        raise SystemExit(f"No se pudo publicar en {room_id}: {code} {r}")
    return r[0]["id"]


def join_room(token, uid, room_id):
    call("POST", "/rest/v1/room_members", token=token,
         body={"room_id": room_id, "uid": uid},
         prefer="resolution=ignore-duplicates,return=minimal")


def wait_nova(token, after_id, timeout=110):
    """Espera la respuesta de Nova posterior al mensaje after_id."""
    t0 = time.time()
    while time.time() - t0 < timeout:
        _, rows = call(
            "GET",
            f"/rest/v1/room_messages?room_id=eq.{AYUDA_ID}"
            f"&sender_uid=eq.{NOVA_UID}&id=gt.{after_id}"
            "&order=id.asc&limit=1&select=id,body",
            token=token)
        if rows:
            return rows[0]["body"], time.time() - t0
        time.sleep(3)
    return None, time.time() - t0


def room_by_slug(token, slug):
    _, rooms = call(
        "GET", f"/rest/v1/rooms?slug=eq.{slug}&select=id,name,owner_uid",
        token=token)
    return rooms[0]


def ask(token, uid, nick, text):
    qid = post_room(token, uid, nick, AYUDA_ID, text)
    reply, dt = wait_nova(token, qid)
    return reply, dt


def main():
    phase = sys.argv[1] if len(sys.argv) > 1 else "1"
    pz_token, pz_uid = refresh(ALPHA)
    ing_token, ing_uid = refresh(ING)
    assert ing_uid == ING_UID, ing_uid
    _, pz_prof = call("GET", f"/rest/v1/profiles?uid=eq.{pz_uid}"
                      "&select=nickname", token=pz_token)
    pz_nick = pz_prof[0]["nickname"]

    if phase == "1":
        col = room_by_slug(ing_token, "colombia")
        eur = room_by_slug(ing_token, "europa")
        join_room(ing_token, ing_uid, col["id"])
        join_room(ing_token, ing_uid, eur["id"])
        # Siembra de temas (palabras repetidas = temas del resumen).
        for txt in [
            "La música de hoy estuvo increíble, pura música en vivo",
            "El fútbol del domingo fue tema obligado, fútbol y más fútbol",
            "Entre música y fútbol se nos fue la tarde conversando",
        ]:
            post_room(ing_token, ing_uid, "Ingenieria", col["id"], txt)
        for txt in [
            "Los viajes por Europa en tren son un viaje soñado",
            "La comida italiana y la comida francesa, qué delicia",
            "Viajes y comida: de eso hablamos siempre por aquí",
        ]:
            post_room(ing_token, ing_uid, "Ingenieria", eur["id"], txt)
        print("Siembra lista en Colombia y Europa.")
        time.sleep(2)

        # C1: sin autoridad -> revisión con folio, sin resumen.
        reply, dt = ask(pz_token, pz_uid, pz_nick,
                        "Nova, ¿qué está pasando en la sala Colombia?")
        print(f"C1 respuesta ({dt:.0f}s): {reply}")
        report("C1 resumen denegado sin filtrar",
               reply is not None and "folio" in reply.lower()
               and "mensajes" not in reply.lower(),
               f"({dt:.0f}s)")

        # C2: pregunta sin respuesta -> derivación + brecha.
        gap_marker = None
        reply, dt = ask(pz_token, pz_uid, pz_nick,
                        "Nova, ¿cómo activo el modo oscuro en la app?")
        print(f"C2a respuesta ({dt:.0f}s): {reply}")
        if reply and reply.startswith("Eso no lo sé todavía"):
            gap_marker = "oscuro"
        else:
            reply, dt = ask(pz_token, pz_uid, pz_nick,
                            "Nova, ¿cuál es la capital de Francia?")
            print(f"C2b respuesta ({dt:.0f}s): {reply}")
            if reply and reply.startswith("Eso no lo sé todavía"):
                gap_marker = "Francia"
        report("C2 pregunta sin respuesta deriva al Staff",
               gap_marker is not None, f"marcador={gap_marker}")
        with open(os.path.join(ROOT, "tools", ".fasec_gap"), "w") as f:
            f.write(gap_marker or "")

        # C3: reporte de brechas sin autoridad -> negativa.
        reply, dt = ask(pz_token, pz_uid, pz_nick,
                        "Nova, ¿cuáles son tus brechas de conocimiento?")
        print(f"C3 respuesta ({dt:.0f}s): {reply}")
        report("C3 reporte de brechas denegado a un miembro",
               reply is not None and "dueño y el Staff" in reply,
               f"({dt:.0f}s)")

        # C7: prueba cruzada de memoria (defecto de Mario).
        reply, dt = ask(ing_token, ing_uid, "Ingenieria",
                        "Nova, ¿cómo funciona el zumbido en ONEchat?")
        print(f"C7a respuesta a Ingeniería ({dt:.0f}s): {reply}")
        reply, dt = ask(pz_token, pz_uid, pz_nick,
                        "Nova, ¿recuerdas de qué estábamos hablando "
                        "antes tú y yo?")
        print(f"C7b respuesta a PruebaZeth ({dt:.0f}s): {reply}")
        low = (reply or "").lower()
        atribuye = ("zumbido" in low and
                    ("hablando" in low or "hablamos" in low
                     or "tema" in low) and
                    "ingenier" not in low and "otra" not in low
                    and "alguien" not in low)
        report("C7 sin atribución cruzada de temas", not atribuye,
               f"({dt:.0f}s)")

        # C8: regresión, pregunta normal.
        reply, dt = ask(pz_token, pz_uid, pz_nick,
                        "Nova, ¿cuántas salas hay en ONEchat?")
        print(f"C8 respuesta ({dt:.0f}s): {reply}")
        report("C8 regresión KB", reply is not None and "30" in reply,
               f"({dt:.0f}s)")

    else:
        # Pre-paso: una brecha fresca bajo el detector (despliegue
        # 16+): pregunta de la app sin hechos en la KB. Su texto
        # debe aparecer después en el reporte de brechas (C6b).
        reply, dt = ask(pz_token, pz_uid, pz_nick,
                        "Nova, ¿cómo exporto mi historial de "
                        "mensajes a PDF?")
        print(f"Pre-brecha respuesta ({dt:.0f}s): {reply}")
        with open(os.path.join(ROOT, "tools", ".fasec_gap"), "w") as f:
            f.write("exporto")
        col = room_by_slug(pz_token, "colombia")
        eur = room_by_slug(pz_token, "europa")
        # C4: dueño de sala pide SU sala -> resumen.
        reply, dt = ask(pz_token, pz_uid, pz_nick,
                        "Nova, dame un resumen de la sala Europa")
        print(f"C4 respuesta ({dt:.0f}s): {reply}")
        report("C4 resumen al dueño de la sala",
               reply is not None and "europa" in reply.lower()
               and "folio" not in reply.lower(),
               f"({dt:.0f}s)")
        # C5: dueño de Europa pide Colombia -> revisión.
        reply, dt = ask(pz_token, pz_uid, pz_nick,
                        "Nova, dame un resumen de la sala Colombia")
        print(f"C5 respuesta ({dt:.0f}s): {reply}")
        report("C5 otra sala sigue denegada al dueño de sala",
               reply is not None and "folio" in reply.lower(),
               f"({dt:.0f}s)")
        # C6: Staff pide cualquier sala + reporte de brechas.
        reply, dt = ask(ing_token, ing_uid, "Ingenieria",
                        "Nova, dame un resumen de la sala Colombia")
        print(f"C6a respuesta ({dt:.0f}s): {reply}")
        report("C6a resumen al Staff",
               reply is not None and "colombia" in reply.lower()
               and "folio" not in reply.lower(),
               f"({dt:.0f}s)")
        try:
            with open(os.path.join(ROOT, "tools", ".fasec_gap")) as f:
                gap_marker = f.read().strip()
        except Exception:
            gap_marker = ""
        reply, dt = ask(ing_token, ing_uid, "Ingenieria",
                        "Nova, ¿qué no supiste responder esta semana?")
        print(f"C6b respuesta ({dt:.0f}s): {reply}")
        report("C6b reporte de brechas al Staff",
               reply is not None and "brechas" in reply.lower()
               and (not gap_marker or gap_marker.lower()
                    in reply.lower()),
               f"({dt:.0f}s) marcador={gap_marker}")

    fails = [r for r in RESULTS if not r[1]]
    print(f"\n{len(RESULTS) - len(fails)}/{len(RESULTS)} OK")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
