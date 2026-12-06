#!/usr/bin/env python3
"""Batería del carril de conversación de Nova (despliegue 20).

Replica la escena en vivo de Mario (2026-12-05): tras una
respuesta de Nova, los comentarios casuales del mismo usuario
quedaban SIN respuesta (la puerta isQuestion los descartaba),
y un mensaje @ a Ingeniería que mencionaba a Nova recibía una
respuesta deflectora en tercera persona.

  S1 pregunta (abre el hilo) → responde
  S2 comentario casual sin «?» → responde (continuación)
  S3 otra broma del hilo → responde (continuación)
  S4 «@Ingenieria Nova no…» → SILENCIO de Nova (no es para ella)
  S5 regresión «¿cuántas salas hay?» → 30

Uso: python3 tools/test_conversacion.py
"""
import sys
import os
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_fasec import (refresh, call, ask, post_room, ALPHA,
                        AYUDA_ID, NOVA_UID, RESULTS, report)


def expect_silence(token, uid, nick, text, wait=25):
    st, rows = call(
        "GET", f"/rest/v1/room_messages?room_id=eq.{AYUDA_ID}"
        "&select=id&order=id.desc&limit=1", token=token)
    last = rows[0]["id"] if rows else 0
    post_room(token, uid, nick, AYUDA_ID, text)
    time.sleep(wait)
    st, rows = call(
        "GET", f"/rest/v1/room_messages?room_id=eq.{AYUDA_ID}"
        f"&id=gt.{last}&sender_uid=eq.{NOVA_UID}"
        "&select=id,body&order=id.asc", token=token)
    return rows or []


def main():
    token, uid = refresh(ALPHA)
    _, prof = call("GET", f"/rest/v1/profiles?uid=eq.{uid}"
                   "&select=nickname", token=token)
    nick = prof[0]["nickname"]

    r, dt = ask(token, uid, nick, "Nova, ¿sabes quién soy?")
    print(f"\nS1 ({dt:.0f}s): {r}")
    report("S1 abre el hilo", r is not None)

    r, dt = ask(token, uid, nick,
                "Jaja buena respuesta, en la mañana eras "
                "como un bot")
    print(f"\nS2 ({dt:.0f}s): {r}")
    report("S2 comentario casual → conversa", r is not None)

    r, dt = ask(token, uid, nick,
                "Igual no te daré una sortija virtual")
    print(f"\nS3 ({dt:.0f}s): {r}")
    report("S3 broma del hilo → conversa", r is not None)

    rows = expect_silence(token, uid, nick,
                          "@Ingenieria Nova no está manteniendo "
                          "una conversación")
    print(f"\nS4 respuestas de Nova: {rows}")
    report("S4 mensaje @ a otra persona → silencio",
           len(rows) == 0)

    r, dt = ask(token, uid, nick, "Nova, ¿cuántas salas hay?")
    print(f"\nS5 ({dt:.0f}s): {r}")
    report("S5 regresión 30 salas",
           r is not None and "30" in r)

    fails = [x for x in RESULTS if not x[1]]
    print(f"\n{len(RESULTS) - len(fails)}/{len(RESULTS)} OK")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
