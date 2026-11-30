import json, subprocess

BASE = "https://jsdyoqmgdkqlkucebjmt.supabase.co"
KEY = "sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-"

def call(method, path, token=None, body=None, prefer=None):
    cmd = ["curl", "-s", "-X", method, BASE + path, "-H", f"apikey: {KEY}", "-w", "\n%{http_code}"]
    if token: cmd += ["-H", f"Authorization: Bearer {token}"]
    if prefer: cmd += ["-H", f"Prefer: {prefer}"]
    if body is not None: cmd += ["-H", "Content-Type: application/json", "-d", json.dumps(body)]
    out = subprocess.run(cmd, capture_output=True, text=True).stdout
    raw, _, code = out.rpartition("\n")
    try: parsed = json.loads(raw) if raw else None
    except Exception: parsed = raw
    return int(code), parsed

PERSONAS = ["Vale.Rojas", "DiegoCL", "Luna_22", "Matias_Ar"]
people = {}
for nick in PERSONAS:
    code, r = call("POST", "/auth/v1/signup", body={})
    if code != 200 or "access_token" not in (r or {}):
        raise SystemExit(f"signup falló para {nick}: {code} {r}")
    tok, uid = r["access_token"], r["user"]["id"]
    code, resp = call("POST", "/rest/v1/profiles", token=tok, body={
        "uid": uid, "nickname": nick, "nickname_lower": nick.lower(),
        "is_guest": True}, prefer="return=minimal")
    if code not in (200, 201):
        raise SystemExit(f"perfil falló para {nick}: {code} {resp}")
    people[nick] = {"token": tok, "uid": uid}
    print("creado:", nick, uid)

# Elegir sala vacía entre candidatas: última actividad más antigua
tok0 = people["Vale.Rojas"]["token"]
_, rooms = call("GET", "/rest/v1/rooms?select=id,slug,name", token=tok0)
by_slug = {r["slug"]: r for r in rooms}
best = None
for slug in ["debates", "amistad", "chile", "mexico", "argentina"]:
    room = by_slug.get(slug)
    if not room: continue
    _, msgs = call("GET", f"/rest/v1/room_messages?room_id=eq.{room['id']}&select=created_at&order=created_at.desc&limit=1", token=tok0)
    last = msgs[0]["created_at"] if msgs else "1970"
    print("sala", slug, "último mensaje:", last)
    if best is None or last < best[1]:
        best = (slug, last, room)
slug, _, room = best
print("SALA ELEGIDA:", slug, room["id"])

for nick, p in people.items():
    call("POST", "/rest/v1/room_members", token=p["token"],
         body={"room_id": room["id"], "uid": p["uid"]},
         prefer="resolution=ignore-duplicates,return=minimal")

json.dump({"room_id": room["id"], "room_slug": slug, "room_name": room["name"],
           "people": people}, open("/tmp/sim_state.json", "w"))
print("estado guardado")
