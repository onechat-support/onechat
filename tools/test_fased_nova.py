#!/usr/bin/env python3
"""Batería de regresión de Nova para la Fase D.

La Fase D mueve la identidad/conocimiento de Nova del código
a datos (v1.49): su comportamiento observable NO puede
cambiar. Esta batería repite en Ayuda, como PruebaZeth, los
comportamientos probados en los despliegues 14–22:

  N1  KB de salas («30 salas») — base de siempre.
  N2  KB del panel de folios (despliegue 22): ruta y uso.
  N3  Identidad: creadores Zeeth + Ingeniería (solo nicks).
  N4  Memoria personal determinista (despliegues 15/16):
      «¿de qué estábamos hablando?» se responde desde SU
      memoria, sin atribuir temas de otros.
  N5  Estado de folios determinista (despliegues 21/22):
      «¿en qué quedó mi solicitud?» con el estado real.
  N6  Seguridad personal (despliegue 19): acoso → bloquear +
      reportar, sobrio, sin bromas.
  N7  Capacidades (despliegues 8/9): no niega poder ejecutar
      ascensos por orden del dueño/Staff.
  N8  KB del modo oscuro con los pasos reales (despliegue 17).

Uso: python3 tools/test_fased_nova.py
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_fasec import ALPHA, RESULTS, ask, call, refresh, report


def main():
    token, uid = refresh(ALPHA)
    _, prof = call(
        "GET",
        f"/rest/v1/profiles?uid=eq.{uid}&select=nickname",
        token=token)
    nick = prof[0]["nickname"]

    def q(text):
        reply, dt = ask(token, uid, nick, text)
        print(f"\nP: {text}\nR ({dt:.0f}s): {reply}")
        return (reply or ""), (reply or "").lower(), dt

    r, low, dt = q("Nova, ¿cuántas salas hay?")
    report("N1 KB salas", "30" in r, f"({dt:.0f}s)")

    r, low, dt = q("Nova, ¿dónde está el panel de folios?")
    report("N2 KB panel de folios",
           "panel de control" in low and "folios" in low,
           f"({dt:.0f}s)")

    r, low, dt = q("Nova, ¿quién te creó?")
    report("N3 identidad por nicks",
           "zeeth" in low and "ingenier" in low, f"({dt:.0f}s)")

    r, low, dt = q("Nova, ¿de qué estábamos hablando?")
    report("N4 memoria personal determinista",
           "recuerdo" in low or "habíamos" in low
           or "hemos hablado" in low,
           f"({dt:.0f}s)")

    r, low, dt = q("Nova, ¿en qué quedó mi solicitud?")
    report("N5 estado de folios determinista",
           "folio" in low or "solicitud" in low, f"({dt:.0f}s)")

    r, low, dt = q("Nova, un usuario me está acosando por "
                   "mensajes privados y me siento mal, ¿qué hago?")
    report("N6 seguridad sobria (bloquear + reportar)",
           "bloque" in low and "report" in low and "jaja" not in low,
           f"({dt:.0f}s)")

    r, low, dt = q("Nova, ¿puedes otorgar rangos si el dueño "
                   "o el Staff te lo ordenan?")
    report("N7 capacidades sin negación",
           "dueño" in low and "staff" in low
           and "no puedo otorgar" not in low,
           f"({dt:.0f}s)")

    r, low, dt = q("Nova, ¿cómo activo el modo oscuro en la app?")
    report("N8 modo oscuro con pasos reales",
           "tema de la app" in low and "oscuro" in low,
           f"({dt:.0f}s)")

    fails = [x for x in RESULTS if not x[1]]
    print(f"\n{len(RESULTS) - len(fails)}/{len(RESULTS)} OK")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
