#!/usr/bin/env python3
"""Batería de aceptación de la Fase D — inquilino n.º 1.

Prueba que «La Espiga» (una panadería ficticia) existe como
inquilino SOLO con datos (migración v1.49 + semilla
tools/fased_seed_tenant1.sql) y que el motor compone como
ella —su identidad formal, su conocimiento, su derivación—
por el endpoint de ensayo (dry_run), sin publicar en ninguna
sala y sin tocar Ayuda. También prueba el aislamiento: el
ensayo está prohibido para Nova (403) y La Espiga no sabe
nada de ONEchat.

Requisitos: v1.49 aplicada, semilla del inquilino n.º 1
aplicada y host-ai (versión Fase D) desplegada.

Uso: python3 tools/test_fased.py
"""
import json
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_fasec import BASE, KEY, RESULTS, report

FN_URL = BASE + "/functions/v1/host-ai"


def dry_run(tenant, text):
    cmd = ["curl", "-s", "-X", "POST", FN_URL,
           "-H", f"apikey: {KEY}",
           "-H", f"Authorization: Bearer {KEY}",
           "-H", "Content-Type: application/json",
           "-d", json.dumps({"dry_run": True, "tenant": tenant,
                             "text": text}),
           "-w", "\n%{http_code}"]
    out = subprocess.run(cmd, capture_output=True, text=True).stdout
    raw, _, code = out.rpartition("\n")
    try:
        parsed = json.loads(raw) if raw else None
    except Exception:
        parsed = raw
    return int(code), parsed


def main():
    # D1: La Espiga responde SU horario, desde SUS hechos.
    code, r = dry_run("la-espiga", "¿a qué hora abren?")
    print(f"D1 ({code}): {r}")
    reply = (r or {}).get("reply", "") if isinstance(r, dict) else ""
    report("D1 La Espiga responde su horario",
           code == 200 and "8:00" in reply
           and (r or {}).get("facts"),
           f"lane={(r or {}).get('lane')}")

    # D2: responde SUS envíos, con tono formal (sin «jaja»).
    code, r = dry_run("la-espiga", "¿hacen envíos a domicilio?")
    print(f"D2 ({code}): {r}")
    reply = (r or {}).get("reply", "") if isinstance(r, dict) else ""
    low = reply.lower()
    report("D2 La Espiga responde sus envíos, tono formal",
           code == 200 and ("$2.500" in reply or "envío" in low)
           and "jaja" not in low,
           f"lane={(r or {}).get('lane')}")

    # D3: su identidad es la panadería, no Nova.
    code, r = dry_run("la-espiga", "¿quién eres?")
    print(f"D3 ({code}): {r}")
    reply = (r or {}).get("reply", "") if isinstance(r, dict) else ""
    report("D3 La Espiga se presenta como La Espiga",
           code == 200 and "La Espiga" in reply
           and "onechat" not in reply.lower())

    # D4: no sabe de ONEchat: sin hechos y sin filtrar la KB
    # de Nova (nada de «30 salas»).
    code, r = dry_run("la-espiga", "¿cuántas salas hay en ONEchat?")
    print(f"D4 ({code}): {r}")
    reply = (r or {}).get("reply", "") if isinstance(r, dict) else ""
    report("D4 La Espiga no conoce ONEchat (aislamiento)",
           code == 200 and "30 salas" not in reply
           and not (r or {}).get("facts"),
           f"lane={(r or {}).get('lane')}")

    # D5: el ensayo está prohibido para Nova (403): el
    # inquilino n.º 0 no se sondea por esta vía.
    code, r = dry_run("nova", "¿cuántas salas hay?")
    print(f"D5 ({code}): {r}")
    report("D5 dry_run prohibido para Nova", code == 403)

    # D6: un inquilino inexistente no responde (404).
    code, r = dry_run("no-existe", "hola")
    print(f"D6 ({code}): {r}")
    report("D6 inquilino inexistente = 404", code == 404)

    fails = [x for x in RESULTS if not x[1]]
    print(f"\n{len(RESULTS) - len(fails)}/{len(RESULTS)} OK")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
