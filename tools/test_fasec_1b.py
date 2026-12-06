#!/usr/bin/env python3
"""Re-prueba de los defectos de la batería Fase C (despliegue 16).

  R1) PruebaZeth vuelve a preguntar por el modo oscuro: Nova NO
      debe inventar pasos; debe declinar (y la brecha debe
      quedar registrada — se verifica en la fase 2, C6b).
  R2) PruebaZeth: «¿recuerdas de qué estábamos hablando antes
      tú y yo?» → respuesta determinista desde SU memoria
      personal: sus temas (incluye su propia pregunta del modo
      oscuro y su solicitud de revisión), SIN inventar pasos y
      SIN atribuirle el zumbido de Ingeniería.

Uso: python3 tools/test_fasec_1b.py
"""
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_fasec import (refresh, call, ask, ALPHA, RESULTS, report)


def main():
    pz_token, pz_uid = refresh(ALPHA)
    _, pz_prof = call("GET", f"/rest/v1/profiles?uid=eq.{pz_uid}"
                      "&select=nickname", token=pz_token)
    pz_nick = pz_prof[0]["nickname"]

    reply, dt = ask(pz_token, pz_uid, pz_nick,
                    "Nova, ¿cómo activo el modo oscuro en la app?")
    print(f"R1 respuesta ({dt:.0f}s): {reply}")
    low = (reply or "").lower()
    # Despliegue 17: la función SÍ existe y la KB ya trae los
    # pasos reales (Perfil → «Tema de la app» → Oscuro). Lo
    # correcto ahora es responder con ESA ruta, no la inventada
    # («Configuración → Apariencia») ni declinar.
    ok = ("tema de la app" in low and "oscuro" in low
          and "apariencia" not in low)
    report("R1 modo oscuro con los pasos reales de la KB", ok,
           f"({dt:.0f}s)")

    reply, dt = ask(pz_token, pz_uid, pz_nick,
                    "Nova, ¿recuerdas de qué estábamos hablando "
                    "antes tú y yo?")
    print(f"R2 respuesta ({dt:.0f}s): {reply}")
    low = (reply or "").lower()
    ok = (reply is not None and "claro que te recuerdo" in low
          and "configuración" not in low and "apariencia" not in low
          and "zumbido" not in low)
    report("R2 memoria personal determinista, sin mezcla", ok,
           f"({dt:.0f}s)")

    fails = [r for r in RESULTS if not r[1]]
    print(f"\n{len(RESULTS) - len(fails)}/{len(RESULTS)} OK")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
