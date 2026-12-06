#!/usr/bin/env python3
"""Ingeniería entra a la sala Ayuda a pedido de Mario.

Uso:
  python3 tools/entrar_ayuda.py saludar   → se une y saluda
  python3 tools/entrar_ayuda.py decir "texto"  → publica un mensaje
  python3 tools/entrar_ayuda.py mirar 90  → vigila N segundos e
      imprime los mensajes nuevos de otros (para responder)
"""
import sys
import os
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_fasec import refresh, call, post_room, join_room, ING

AYUDA = "a755b610-5c1f-4d35-92a5-0f9625962159"


def nick_of(token, uid):
    _, prof = call("GET", f"/rest/v1/profiles?uid=eq.{uid}"
                   "&select=nickname", token=token)
    return prof[0]["nickname"]


def last_msgs(token, n=6):
    _, rows = call(
        "GET", f"/rest/v1/room_messages?room_id=eq.{AYUDA}"
        f"&select=id,sender_uid,sender_nickname,body,kind,"
        f"created_at&order=id.desc&limit={n}", token=token)
    return list(reversed(rows or []))


def main():
    token, uid = refresh(ING)
    nick = nick_of(token, uid)
    mode = sys.argv[1] if len(sys.argv) > 1 else "saludar"
    if mode == "saludar":
        join_room(token, uid, AYUDA)
        post_room(token, uid, nick, AYUDA,
                  "Hola 👋 Soy Ingeniería. Mario me pidió pasar "
                  "por Ayuda un momento, así que aquí estoy.")
        print("Ingeniería saludó en Ayuda.")
    elif mode == "decir":
        join_room(token, uid, AYUDA)
        post_room(token, uid, nick, AYUDA, sys.argv[2])
        print("Mensaje publicado.")
    elif mode == "mirar":
        secs = int(sys.argv[2]) if len(sys.argv) > 2 else 90
        seen = {m["id"] for m in last_msgs(token, 30)}
        end = time.time() + secs
        nuevos = []
        while time.time() < end:
            time.sleep(10)
            for m in last_msgs(token, 30):
                if m["id"] not in seen and m["sender_uid"] != uid:
                    seen.add(m["id"])
                    nuevos.append(m)
                    print(f"[{m['sender_nickname']}] {m['body']}",
                          flush=True)
        if not nuevos:
            print("(sin mensajes nuevos)")
    else:
        print("modo desconocido")
        sys.exit(1)


if __name__ == "__main__":
    main()
