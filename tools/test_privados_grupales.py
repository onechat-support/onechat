#!/usr/bin/env python3
"""
Pruebas API de los privados grupales (migración v1.38) — ONEchat.

REQUISITO: la migración supabase/schema_v1_38_privados_grupales.sql
ya aplicada en el proyecto. Sin ella, todo falla (no existe la
columna conversations.kind ni las RPC de grupo).

Uso:  python3 tools/test_privados_grupales.py
Sale con código 0 si las 5 pruebas de API pasan. La prueba 6
(Centinel) es una comprobación SQL de una línea, incluida al
final como texto: se corre en el editor SQL de Supabase.

Crea cuentas invitadas efímeras ZethGrp* (sesión anónima +
perfil), el patrón de pruebas de siempre. Los mensajes caen con
la purga de 3 h; los perfiles de prueba se quedan (limpieza
habitual del proyecto).
"""
import json
import subprocess
import sys
import time

BASE = "https://jsdyoqmgdkqlkucebjmt.supabase.co"
KEY = "sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-"
PROFILE_COLS = (
    "uid,nickname,nickname_lower,nickname_color,bio,photo_url,"
    "is_guest,global_role,language,country,gender,birth_year,"
    "theme_mode,profile_views,created_at,last_seen_at,"
    "show_in_directory,is_premium,conduct_accepted_at,"
    "dm_open,whispers_open,show_system_notices,"
    "sound_enabled,vibrate_enabled,nudges_open,skin"
)
SUF = str(int(time.time()))[-6:]
FAILURES = []


def curl(method, path, token=None, body=None, params=""):
    url = f"{BASE}{path}{params}"
    cmd = ["curl", "-s", "-X", method, url,
           "-H", f"apikey: {KEY}",
           "-H", "Content-Type: application/json"]
    if token:
        cmd += ["-H", f"Authorization: Bearer {token}"]
    if body is not None:
        cmd += ["-H", "Prefer: return=representation",
                "-d", json.dumps(body)]
    out = subprocess.run(cmd, capture_output=True, text=True).stdout
    try:
        return json.loads(out) if out else None
    except json.JSONDecodeError:
        return {"raw": out}


def check(name, cond, detail=""):
    print(("  OK  " if cond else " FAIL ") + name +
          (f" — {detail}" if detail and not cond else ""))
    if not cond:
        FAILURES.append(name)


def make_user(tag):
    """Sesión anónima + perfil invitado ZethGrp<tag><sufijo>."""
    s = curl("POST", "/auth/v1/signup", body={})
    token, uid = s["access_token"], s["user"]["id"]
    nick = f"ZethGrp{tag}{SUF}"
    p = curl("POST", "/rest/v1/profiles", token=token,
             params=f"?select={PROFILE_COLS}",
             body={"uid": uid, "nickname": nick,
                   "nickname_lower": nick.lower(), "is_guest": True})
    if isinstance(p, list):
        p = p[0] if p else {}
    assert isinstance(p, dict) and p.get("uid") == uid, f"perfil {tag}: {p}"
    return {"token": token, "uid": uid, "nick": nick}


def rpc(user, fn, params):
    return curl("POST", f"/rest/v1/rpc/{fn}", token=user["token"],
                body=params)


def get(user, path, params=""):
    return curl("GET", path, token=user["token"], params=params)


def pair(a, b):
    return (a, b) if a < b else (b, a)


def create_dm(a_user, b_user):
    ua, ub = pair(a_user["uid"], b_user["uid"])
    r = curl("POST", "/rest/v1/conversations", token=a_user["token"],
             body={"user_a": ua, "user_b": ub})
    if isinstance(r, list):
        r = r[0] if r else {}
    assert isinstance(r, dict) and r.get("id"), f"crear dm: {r}"
    return r["id"]


def send(user, conv, body, kind=None):
    row = {"conversation_id": conv, "sender_uid": user["uid"],
           "body": body}
    if kind:
        row["kind"] = kind
        row.pop("body", None)
    r = curl("POST", "/rest/v1/direct_messages",
             token=user["token"], body=row)
    if isinstance(r, list) and len(r) == 1:
        return r[0]
    return r


def messages(user, conv):
    rows = get(user, "/rest/v1/direct_messages",
               f"?conversation_id=eq.{conv}&select=id,sender_uid,kind,body"
               "&order=created_at.asc")
    return rows if isinstance(rows, list) else []


def main():
    print(f"== Privados grupales v1.38 (sufijo {SUF}) ==")
    A = make_user("A")
    B = make_user("B")
    C = make_user("C")
    D = make_user("D")

    # ---------- Prueba 1: ciclo completo ----------
    print("Prueba 1: convertir, invitar, aceptar, escribir, leer")
    conv = create_dm(A, B)
    send(A, conv, "hola B, esto era un 1:1")
    r = rpc(A, "convert_to_group", {"p_conversation": conv})
    check("convertir devuelve true", r is True, str(r))
    convrow = get(A, "/rest/v1/conversations", f"?id=eq.{conv}&select=*")
    check("la conversación es kind='group'",
          convrow and convrow[0]["kind"] == "group", str(convrow))
    inv = rpc(A, "invite_to_group",
              {"p_conversation": conv, "p_invitee": C["uid"]})
    check("invitar devuelve id", isinstance(inv, str), str(inv))
    mine = rpc(C, "group_my_invites", {})
    check("C ve su invitación pendiente",
          isinstance(mine, list) and len(mine) == 1 and
          mine[0]["conversation_id"] == conv, str(mine))
    r = rpc(C, "respond_group_invite",
            {"p_invite": inv, "p_accept": True})
    check("C acepta y devuelve la conversación", r == conv, str(r))
    send(C, conv, "hola grupo, soy C")
    bodies_a = [m["body"] for m in messages(A, conv)]
    bodies_b = [m["body"] for m in messages(B, conv)]
    check("A lee el mensaje de C", "hola grupo, soy C" in bodies_a)
    check("B lee el mensaje de C", "hola grupo, soy C" in bodies_b)
    kinds = [m["kind"] for m in messages(A, conv)]
    check("hay mensajes de sistema (created/joined)",
          kinds.count("system") >= 2, str(kinds))
    check("D (no miembro) NO lee los mensajes",
          messages(D, conv) == [])
    dconv = get(D, "/rest/v1/conversations", f"?id=eq.{conv}&select=id")
    check("D NO ve la conversación", dconv == [], str(dconv))
    dsend = send(D, conv, "intruso")
    check("D NO puede escribir en el grupo",
          isinstance(dsend, dict) and "code" in dsend, str(dsend))

    # ---------- Prueba 2: rechazo ----------
    print("Prueba 2: invitación rechazada no da acceso")
    inv_d = rpc(A, "invite_to_group",
                {"p_conversation": conv, "p_invitee": D["uid"]})
    rpc(D, "respond_group_invite",
        {"p_invite": inv_d, "p_accept": False})
    check("D sigue sin leer tras rechazar", messages(D, conv) == [])
    members = get(A, "/rest/v1/conversation_members",
                  f"?conversation_id=eq.{conv}&select=uid")
    check("D no quedó como miembro",
          all(m["uid"] != D["uid"] for m in members), str(members))

    # ---------- Prueba 3: salida ----------
    print("Prueba 3: C sale y deja de leer")
    rpc(C, "leave_group", {"p_conversation": conv})
    send(A, conv, "mensaje posterior a la salida de C")
    after = [m["body"] for m in messages(C, conv)]
    check("C ya no lee mensajes del grupo",
          "mensaje posterior a la salida de C" not in after,
          str(after))
    csend = send(C, conv, "ya no debería poder")
    check("C ya no puede escribir",
          isinstance(csend, dict) and "code" in csend, str(csend))

    # ---------- Prueba 4: regresión 1:1 ----------
    print("Prueba 4: 1:1 nuevo tras la conversión + reacciones + zumbido")
    dm2 = create_dm(A, B)
    check("el 1:1 nuevo es OTRA conversación", dm2 != conv)
    row2 = get(A, "/rest/v1/conversations", f"?id=eq.{dm2}&select=kind")
    check("el 1:1 nuevo es kind='dm'",
          row2 and row2[0]["kind"] == "dm", str(row2))
    check("C (del grupo) NO ve el 1:1 nuevo",
          get(C, "/rest/v1/conversations",
              f"?id=eq.{dm2}&select=id") == [])
    check("D tampoco ve el 1:1 nuevo",
          get(D, "/rest/v1/conversations",
              f"?id=eq.{dm2}&select=id") == [])
    m1 = send(A, dm2, "privado de verdad")
    check("mensaje 1:1 enviado", isinstance(m1, dict) and "id" in m1,
          str(m1))
    reac = curl("POST", "/rest/v1/dm_reactions", token=B["token"],
                body={"message_id": m1["id"], "uid": B["uid"],
                      "emoji": "👍"})
    if isinstance(reac, list):
        reac = reac[0] if reac else {}
    check("reacción en el 1:1 funciona",
          isinstance(reac, dict) and reac.get("emoji") == "👍",
          str(reac))
    nud = send(B, dm2, None, kind="nudge")
    check("zumbido en el 1:1 funciona",
          isinstance(nud, dict) and nud.get("kind") == "nudge",
          str(nud))
    # Y en el grupo: reacción y zumbido grupal de A, leídos por B.
    gmsg = send(A, conv, "mensaje de grupo para reaccionar")
    greac = curl("POST", "/rest/v1/dm_reactions", token=B["token"],
                 body={"message_id": gmsg["id"], "uid": B["uid"],
                       "emoji": "❤️"})
    if isinstance(greac, list):
        greac = greac[0] if greac else {}
    check("reacción en el grupo funciona",
          isinstance(greac, dict) and greac.get("emoji") == "❤️",
          str(greac))
    gnud = send(A, conv, None, kind="nudge")
    check("zumbido grupal se inserta",
          isinstance(gnud, dict) and gnud.get("kind") == "nudge",
          str(gnud))

    # ---------- Prueba 5: tope de 12 ----------
    print("Prueba 5: tope de 12 miembros (al invitar y al aceptar)")
    conv2 = create_dm(A, D)
    rpc(A, "convert_to_group", {"p_conversation": conv2})
    fillers = [make_user(f"F{i}") for i in range(9)]  # A,D + 9 = 11
    for f in fillers:
        iv = rpc(A, "invite_to_group",
                 {"p_conversation": conv2, "p_invitee": f["uid"]})
        rpc(f, "respond_group_invite",
            {"p_invite": iv, "p_accept": True})
    cnt = get(A, "/rest/v1/conversation_members",
              f"?conversation_id=eq.{conv2}&select=uid")
    check("el grupo llega a 11 miembros", len(cnt) == 11, str(len(cnt)))
    iv_b = rpc(A, "invite_to_group",
               {"p_conversation": conv2, "p_invitee": B["uid"]})
    iv_last = rpc(A, "invite_to_group",
                  {"p_conversation": conv2, "p_invitee": C["uid"]})
    check("con 11 miembros aún se puede invitar",
          isinstance(iv_b, str) and isinstance(iv_last, str),
          f"{iv_b} / {iv_last}")
    rpc(fillers[0], "leave_group", {"p_conversation": conv2})
    # Quedan 10; entra C (11) y luego B intenta aceptar... primero
    # C acepta (11), otro relleno vuelve (no puede: sin invitación)
    rpc(C, "respond_group_invite",
        {"p_invite": iv_last, "p_accept": True})
    iv_f = rpc(A, "invite_to_group",
               {"p_conversation": conv2, "p_invitee": fillers[0]["uid"]})
    rpc(fillers[0], "respond_group_invite",
        {"p_invite": iv_f, "p_accept": True})  # 12 miembros
    cnt = get(A, "/rest/v1/conversation_members",
              f"?conversation_id=eq.{conv2}&select=uid")
    check("el grupo llega a 12 miembros", len(cnt) == 12, str(len(cnt)))
    r = rpc(B, "respond_group_invite",
            {"p_invite": iv_b, "p_accept": True})
    check("aceptar con el grupo lleno es rechazado (group_full)",
          isinstance(r, dict) and "group_full" in json.dumps(r), str(r))
    G = make_user("G")
    r = rpc(A, "invite_to_group",
            {"p_conversation": conv2, "p_invitee": G["uid"]})
    check("invitar con el grupo lleno es rechazado (group_full)",
          isinstance(r, dict) and "group_full" in json.dumps(r), str(r))

    print()
    if FAILURES:
        print(f"RESULTADO: {len(FAILURES)} comprobaciones FALLARON:")
        for f in FAILURES:
            print(" -", f)
        return 1
    print("RESULTADO: pruebas 1–5 SUPERADAS.")
    print()
    print("Prueba 6 (Centinel) — correr en el editor SQL de Supabase:")
    print("  select tgname, tgenabled from pg_trigger")
    print("   where tgname in ('trg_safety_dm','trg_safety_room',")
    print("                    'trg_safety_whisper');")
    print("  → las tres deben existir y estar habilitadas (tgenabled='O').")
    return 0


if __name__ == "__main__":
    sys.exit(main())
