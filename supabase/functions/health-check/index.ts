// ONEchat — health-check (v1.32)
// Vigilante de los servicios primordiales: lo invoca pg_cron
// cada 15 minutos ('health-check-15min', migración v1.32) y
// deja una fila por servicio en service_checks. El panel
// «Estado de servicios» del Dashboard global (RPC
// dashboard_services) lee esa bitácora. Nace de los incidentes
// del 2026-11-30: el registro por correo caído 3 días sin que
// nadie lo notara y el bot UNO mudo ante !app.
//
// Servicios comprobados en cada pasada:
//  - auth:        GET /auth/v1/health → online si 200.
//  - website:     getonechat.com y getonechat.com/chat/ →
//                 online si ambos 200.
//  - bot_uno:     latido 'last_run' que host-bot sella en
//                 bot_state en cada pasada: online si tiene
//                 menos de 3 minutos; unknown si aún no hay
//                 sello; error si el sello está vencido.
//  - email_signup (la prueba reina, SOLO cada 6 horas):
//                 un registro real con el correo canario
//                 onechat.support+canary@gmail.com; online si
//                 la respuesta trae confirmation_sent_at (el
//                 correo de confirmación se emitió). El
//                 usuario canario se borra de inmediato con
//                 la API admin. Si aún no tocan las 6 horas
//                 no se escribe fila nueva de este servicio.
import { createClient } from "jsr:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
// Clave publishable: PÚBLICA por diseño (vive en la app
// cliente y en las migraciones); se usa como apikey para las
// llamadas que haría un cliente cualquiera (health y signup).
const PUBLISHABLE_KEY = "sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-";
const CANARY_EMAIL = "onechat.support+canary@gmail.com";
const CANARY_EVERY_MS = 6 * 3600 * 1000;
const BOT_FRESH_MS = 3 * 60 * 1000;

// deno-lint-ignore no-explicit-any
type DB = any;

async function record(
  db: DB,
  service: string,
  status: string,
  detail: string,
) {
  await db.from("service_checks").insert({ service, status, detail });
}

async function checkAuth(db: DB) {
  try {
    const r = await fetch(`${SUPABASE_URL}/auth/v1/health`, {
      headers: { apikey: PUBLISHABLE_KEY },
    });
    await r.text();
    await record(
      db,
      "auth",
      r.status === 200 ? "online" : "error",
      r.status === 200
        ? "Auth responde (health 200)"
        : `Auth devolvió HTTP ${r.status} en /auth/v1/health`,
    );
    return r.status === 200;
  } catch (e) {
    await record(db, "auth", "error", `Sin respuesta de Auth: ${e}`);
    return false;
  }
}

async function checkWebsite(db: DB) {
  const urls = ["https://getonechat.com/", "https://getonechat.com/chat/"];
  const codes: string[] = [];
  let ok = true;
  for (const u of urls) {
    try {
      const r = await fetch(u, { redirect: "follow" });
      await r.text();
      codes.push(`${u.replace("https://getonechat.com", "") || "/"} ${r.status}`);
      if (r.status !== 200) ok = false;
    } catch (e) {
      codes.push(`${u} sin respuesta (${e})`);
      ok = false;
    }
  }
  await record(
    db,
    "website",
    ok ? "online" : "error",
    `Respuestas: ${codes.join(" · ")}`,
  );
  return ok;
}

async function checkBot(db: DB) {
  const { data } = await db.from("bot_state")
    .select("value")
    .eq("key", "last_run")
    .maybeSingle();
  const at = data?.value?.at as string | undefined;
  if (!at) {
    await record(
      db,
      "bot_uno",
      "unknown",
      "host-bot aún no sella su latido (last_run sin datos)",
    );
    return false;
  }
  const ageMs = Date.now() - new Date(at).getTime();
  const fresh = ageMs >= 0 && ageMs < BOT_FRESH_MS;
  await record(
    db,
    "bot_uno",
    fresh ? "online" : "error",
    fresh
      ? `Última pasada de host-bot hace ${Math.max(1, Math.round(ageMs / 1000))} s`
      : `host-bot no corre desde ${at} (más de 3 min)`,
  );
  return fresh;
}

async function checkEmailSignup(db: DB) {
  // ¿Toca la prueba reina? Solo si la última comprobación de
  // este servicio tiene más de 6 horas (o no existe ninguna).
  const { data: last } = await db.from("service_checks")
    .select("checked_at")
    .eq("service", "email_signup")
    .order("checked_at", { ascending: false })
    .limit(1);
  const lastAt = last?.[0]?.checked_at
    ? new Date(last[0].checked_at).getTime()
    : 0;
  if (Date.now() - lastAt < CANARY_EVERY_MS) {
    return "skipped";
  }

  const password = `${crypto.randomUUID()}Aa1!`;
  let status = "error";
  let detail = "";
  let canaryId: string | null = null;
  try {
    const r = await fetch(`${SUPABASE_URL}/auth/v1/signup`, {
      method: "POST",
      headers: {
        apikey: PUBLISHABLE_KEY,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        email: CANARY_EMAIL,
        password,
        data: { nickname: "CanarioSalud" },
      }),
    });
    // deno-lint-ignore no-explicit-any
    const body: any = await r.json().catch(() => ({}));
    canaryId = body?.id ?? null;
    if (r.status === 200 && body?.confirmation_sent_at) {
      status = "online";
      detail = "Registro canario OK: el correo de confirmación se emitió";
    } else {
      detail = `Signup canario HTTP ${r.status}: ${
        body?.msg ?? body?.message ?? JSON.stringify(body).slice(0, 200)
      }`;
    }
  } catch (e) {
    detail = `Signup canario sin respuesta: ${e}`;
  }

  // Limpieza inmediata del usuario canario (API admin).
  if (canaryId) {
    try {
      await fetch(`${SUPABASE_URL}/auth/v1/admin/users/${canaryId}`, {
        method: "DELETE",
        headers: {
          apikey: SERVICE_KEY,
          Authorization: `Bearer ${SERVICE_KEY}`,
        },
      });
    } catch (e) {
      console.error("canary cleanup:", e);
    }
  }

  await record(db, "email_signup", status, detail);
  return status;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  const db = createClient(SUPABASE_URL, SERVICE_KEY);
  const summary: Record<string, unknown> = { ok: true };
  try {
    summary.auth = await checkAuth(db);
  } catch (e) {
    console.error("auth check:", e);
  }
  try {
    summary.website = await checkWebsite(db);
  } catch (e) {
    console.error("website check:", e);
  }
  try {
    summary.bot_uno = await checkBot(db);
  } catch (e) {
    console.error("bot check:", e);
  }
  try {
    summary.email_signup = await checkEmailSignup(db);
  } catch (e) {
    console.error("signup check:", e);
  }
  return json(summary);
});
