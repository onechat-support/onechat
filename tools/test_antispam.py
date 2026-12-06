#!/usr/bin/env python3
"""Batería en vivo del sistema anti-spam v1.43 (2026-12-05).

Prueba, contra el Supabase real:
  A) Sala normal (Europa) con PruebaZeth: texto >500 anulado,
     teléfono/RUT/SSN anulados, número inocente de 8 dígitos OK,
     ráfaga 5/15 s -> silencio de 1 min + nota 'mod:spam'.
  B) Sala Ayuda con PruebaZeth: todo pasa, sin silencio.
  C) Ingeniería (exenta) en la sala normal: ráfaga y datos pasan.
  D) Privado 1:1 PruebaZeth -> Ingeniería: teléfono y texto largo OK.
  E) Nova en Ayuda: dos preguntas seguidas, ambas respondidas.

Uso: python3 tools/test_antispam.py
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
        # Respaldo: login con contraseña (solo Ingeniería lo trae).
        raise SystemExit(f"Renovación falló ({code}): {r}")
    with open(path, "w") as f:
        json.dump({"refresh_token": r["refresh_token"],
                   "access_token": r["access_token"],
                   "uid": r["user"]["id"]}, f)
    os.chmod(path, 0o600)
    return r["access_token"], r["user"]["id"]


def post_room(token, uid, nick, room_id, text):
    return call("POST", "/rest/v1/room_messages", token=token, body={
        "room_id": room_id, "sender_uid": uid, "body": text,
        "sender_nickname": nick,
    }, prefer="return=representation")


def join_room(token, uid, room_id):
    call("POST", "/rest/v1/room_members", token=token,
         body={"room_id": room_id, "uid": uid},
         prefer="resolution=ignore-duplicates,return=minimal")


def err_text(resp):
    return json.dumps(resp, ensure_ascii=False) if resp else ""


def main():
    pz_token, pz_uid = refresh(ALPHA)
    ing_token, ing_uid = refresh(ING)
    assert ing_uid == ING_UID, ing_uid

    # Sala tranquila para las pruebas: Europa.
    _, rooms = call("GET", "/rest/v1/rooms?slug=eq.europa&select=id,name",
                    token=pz_token)
    room = rooms[0]
    rid, rname = room["id"], room["name"]
    print(f"Sala de pruebas: {rname} ({rid})")

    join_room(pz_token, pz_uid, rid)
    join_room(ing_token, ing_uid, rid)

    long_text = "Prueba anti-spam: " + "x" * 600
    phone = "Prueba anti-spam: mi número de prueba es +56 9 1234 5678"
    rut = "Prueba anti-spam: mi RUT de prueba es 12.345.678-5"
    ssn = "Prueba anti-spam: mi SSN de prueba es 123-45-6789"

    # ---------- A) Sala normal / PruebaZeth ----------
    code, r = post_room(pz_token, pz_uid, "PruebaZeth", rid, long_text)
    report("A1 texto >500 anulado", code >= 400 and
           "ANTISPAM_TOO_LONG" in err_text(r), f"({code})")

    code, r = post_room(pz_token, pz_uid, "PruebaZeth", rid, phone)
    report("A2 teléfono anulado", code >= 400 and
           "ANTISPAM_ID_DATA" in err_text(r), f"({code})")

    code, r = post_room(pz_token, pz_uid, "PruebaZeth", rid, rut)
    report("A3 RUT válido anulado", code >= 400 and
           "ANTISPAM_ID_DATA" in err_text(r), f"({code})")

    code, r = post_room(pz_token, pz_uid, "PruebaZeth", rid, ssn)
    report("A4 SSN anulado", code >= 400 and
           "ANTISPAM_ID_DATA" in err_text(r), f"({code})")

    code, r = post_room(pz_token, pz_uid, "PruebaZeth", rid,
                        "Prueba anti-spam: el código es 12345678")
    report("A5 número inocente de 8 dígitos pasa", code in (200, 201),
           f"({code})")

    print("Esperando 16 s para una ventana de ráfaga limpia…")
    time.sleep(16)
    ok_burst = True
    for i in range(1, 6):
        code, r = post_room(pz_token, pz_uid, "PruebaZeth", rid,
                            f"Prueba anti-spam: ráfaga {i} de 5")
        if code not in (200, 201):
            ok_burst = False
    report("A6 ráfaga: los 5 mensajes entran", ok_burst)

    _, rows = call("GET", "/rest/v1/room_members?room_id=eq." + rid +
                   "&uid=eq." + pz_uid + "&select=muted_until",
                   token=pz_token)
    muted_until = rows[0]["muted_until"] if rows else None
    report("A7 silencio de ~1 min aplicado", bool(muted_until),
           f"(muted_until={muted_until})")

    _, rows = call("GET", "/rest/v1/room_messages?room_id=eq." + rid +
                   "&body=eq.mod:spam&kind=eq.system"
                   "&order=created_at.desc&limit=1", token=pz_token)
    report("A8 nota del sistema 'mod:spam' en la sala", bool(rows))

    code, r = post_room(pz_token, pz_uid, "PruebaZeth", rid,
                        "Prueba anti-spam: ¿sigo silenciado?")
    report("A9 sexto mensaje bloqueado por el silencio", code >= 400,
           f"({code})")

    # ---------- B) Ayuda / PruebaZeth: sin límites ----------
    join_room(pz_token, pz_uid, AYUDA_ID)
    code, _ = post_room(pz_token, pz_uid, "PruebaZeth", AYUDA_ID, long_text)
    report("B1 Ayuda: texto >500 pasa", code in (200, 201), f"({code})")
    code, _ = post_room(pz_token, pz_uid, "PruebaZeth", AYUDA_ID, phone)
    report("B2 Ayuda: teléfono pasa", code in (200, 201), f"({code})")
    ok_b = True
    for i in range(1, 6):
        code, _ = post_room(pz_token, pz_uid, "PruebaZeth", AYUDA_ID,
                            f"Prueba anti-spam en Ayuda: ráfaga {i} de 5")
        if code not in (200, 201):
            ok_b = False
    report("B3 Ayuda: ráfaga de 5 pasa entera", ok_b)
    _, rows = call("GET", "/rest/v1/room_members?room_id=eq." + AYUDA_ID +
                   "&uid=eq." + pz_uid + "&select=muted_until",
                   token=pz_token)
    report("B4 Ayuda: sin silencio tras la ráfaga",
           bool(rows) and not rows[0]["muted_until"])

    # ---------- C) Ingeniería exenta en sala normal ----------
    ok_c = True
    for i in range(1, 7):
        code, _ = post_room(ing_token, ing_uid, "Ingenieria", rid,
                            f"Prueba anti-spam (exenta): ráfaga {i} de 6")
        if code not in (200, 201):
            ok_c = False
    report("C1 Ingeniería: ráfaga de 6 pasa entera", ok_c)
    code, _ = post_room(ing_token, ing_uid, "Ingenieria", rid, phone)
    report("C2 Ingeniería: teléfono pasa (exenta)", code in (200, 201),
           f"({code})")
    _, rows = call("GET", "/rest/v1/room_members?room_id=eq." + rid +
                   "&uid=eq." + ing_uid + "&select=muted_until",
                   token=ing_token)
    report("C3 Ingeniería: sin silencio",
           bool(rows) and not rows[0]["muted_until"])

    # ---------- D) Privado 1:1 sin anti-spam ----------
    a, b = sorted([pz_uid, ing_uid])
    _, convs = call("GET", "/rest/v1/conversations?user_a=eq." + a +
                    "&user_b=eq." + b + "&kind=eq.dm&select=id",
                    token=pz_token)
    if convs:
        conv_id = convs[0]["id"]
    else:
        _, c = call("POST", "/rest/v1/conversations", token=pz_token,
                    body={"user_a": a, "user_b": b},
                    prefer="return=representation")
        conv_id = c[0]["id"]
    dm_body = ("Prueba anti-spam en privado: mi número de prueba es "
               "+56 9 1234 5678 y además " + "y" * 600)
    code, r = call("POST", "/rest/v1/direct_messages", token=pz_token,
                   body={"conversation_id": conv_id,
                         "sender_uid": pz_uid, "body": dm_body},
                   prefer="return=minimal")
    report("D1 Privado: teléfono + texto largo pasan", code in (200, 201),
           f"({code})")

    # ---------- E) Nova: dos preguntas seguidas ----------
    t0 = time.time()
    code, q1 = post_room(pz_token, pz_uid, "PruebaZeth", AYUDA_ID,
                         "Nova, ¿cuántas salas hay en ONEchat?")
    q1_id = q1[0]["id"] if q1 else 0
    t1 = time.time()
    code, q2 = post_room(pz_token, pz_uid, "PruebaZeth", AYUDA_ID,
                         "Nova, ¿cómo puedo cambiar mi nick?")
    q2_id = q2[0]["id"] if q2 else 0
    print(f"Preguntas publicadas: #{q1_id} y #{q2_id}; esperando a Nova…")
    replies = []
    deadline = time.time() + 120
    while time.time() < deadline and len(replies) < 2:
        _, rows = call("GET", "/rest/v1/room_messages?room_id=eq." +
                       AYUDA_ID + "&sender_uid=eq." + NOVA_UID +
                       "&id=gt." + str(q1_id) +
                       "&select=id,body,created_at&order=id.asc",
                       token=pz_token)
        replies = rows or []
        if len(replies) < 2:
            time.sleep(3)
    report("E1 Nova responde la primera pregunta", len(replies) >= 1,
           f"({len(replies)} respuestas)")
    report("E2 Nova responde la segunda pregunta seguida",
           len(replies) >= 2)
    for r in replies[:2]:
        print("   Nova:", (r["body"] or "")[:110].replace("\n", " "))
    print(f"Tiempo total de la batería E: {time.time() - t0:.0f} s")

    print("\n===== RESUMEN =====")
    bad = [n for n, ok, _ in RESULTS if not ok]
    for n, ok, d in RESULTS:
        print(f"{'OK  ' if ok else 'FALLA'} {n} {d}")
    print(f"\n{len(RESULTS) - len(bad)}/{len(RESULTS)} superadas")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
