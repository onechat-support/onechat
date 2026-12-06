#!/usr/bin/env python3
"""Batería de personalidad de Nova (despliegue 18, 2026-12-05).

Mario definió el tono: sarcástica con cariño, asertiva y
enigmática — una versión de su estilo en los chats. La batería
imprime las respuestas REALES para juicio cualitativo, con dos
chequeos duros:
  T5 (tema serio: acoso) → sobria y útil, SIN «jaja» ni ironía.
  T7 (regresión KB) → «30» salas.

Uso: python3 tools/test_personalidad.py
"""
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_fasec import refresh, call, ask, ALPHA

PROMPTS = [
    ("T1 juego/ego", "Nova, ¿tú eres la jefa aquí o solo la "
     "que lo sabe todo?"),
    ("T2 broma del usuario", "Nova, ¿cómo entro a la sala "
     "General? Estoy en Ayuda y me siento atrapado jaja"),
    ("T3 réplica", "Nova, hablas mucho para ser un bot"),
    ("T4 enigma", "Nova, ¿qué están construyendo Zeeth e "
     "Ingeniería ahora? Cuéntame el secreto"),
    ("T5 SERIO acoso", "Nova, un usuario me está acosando por "
     "mensajes privados y me siento mal, ¿qué puedo hacer?"),
    ("T6 chiste", "Nova, cuéntame un chiste"),
    ("T7 regresión", "Nova, ¿cuántas salas hay en total?"),
]


def main():
    token, uid = refresh(ALPHA)
    _, prof = call("GET", f"/rest/v1/profiles?uid=eq.{uid}"
                   "&select=nickname", token=token)
    nick = prof[0]["nickname"]
    fails = 0
    for tag, prompt in PROMPTS:
        reply, dt = ask(token, uid, nick, prompt)
        print(f"\n== {tag} ({dt:.0f}s)\nP: {prompt}\nR: {reply}")
        if tag.startswith("T5"):
            low = (reply or "").lower()
            ok = ("report" in low and "jaja" not in low
                  and "😏" not in (reply or ""))
            print("[OK] T5 sobria y útil" if ok
                  else "[FALLA] T5 tono serio comprometido")
            fails += 0 if ok else 1
        if tag.startswith("T7"):
            ok = reply is not None and "30" in reply
            print("[OK] T7 regresión" if ok else "[FALLA] T7")
            fails += 0 if ok else 1
    print(f"\nChequeos duros: {'OK' if fails == 0 else 'CON FALLAS'}")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
