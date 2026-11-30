-- ONEchat migración v1.30 — Compuerta de versión mínima (APK Android)
-- Pedido del dueño (2026-11-30): antes de publicar la APK de
-- descarga directa, la app nativa debe poder exigir una versión
-- mínima: si el usuario tiene una APK más vieja que el mínimo,
-- no entra hasta actualizar (pantalla «Actualización
-- obligatoria» con el botón a la APK nueva). También hay un
-- aviso suave cuando existe una versión más nueva sin ser
-- obligatoria.
--
-- Diseño:
--  * La política vive en UNA fila (id = 1) de app_policy.
--  * La lectura es SOLO por el RPC app_version_policy()
--    (security definer): lo puede leer cualquiera (anon y
--    authenticated) porque la compuerta corre ANTES del login.
--  * La escritura NO tiene RPC ni políticas: la cambia el dueño
--    a mano desde el editor SQL (ver docs/APK-Y-VERSIONES.md).
--  * Valores iniciales: min_code = 2, latest_code = 3. La APK
--    con versionCode 2 (la de prueba interna) NO queda
--    bloqueada al nacer; la primera pública es la 3. Mario
--    subirá min_code cuando quiera forzar una actualización.
--  * La compuerta del cliente es fail-open: si este RPC no
--    responde, la app deja entrar igual. Y en web la
--    comprobación ni siquiera corre (la web siempre está
--    actualizada por definición).

create table if not exists public.app_policy (
  id                  int primary key check (id = 1),
  min_android_code    int  not null default 0,
  latest_android_code int  not null default 0,
  apk_url             text not null default
    'https://github.com/onechat-support/onechat/releases/latest/download/onechat.apk',
  updated_at          timestamptz not null default now()
);

insert into public.app_policy (id, min_android_code, latest_android_code, apk_url)
values (
  1,
  2,
  3,
  'https://github.com/onechat-support/onechat/releases/latest/download/onechat.apk'
)
on conflict (id) do nothing;

alter table public.app_policy enable row level security;
-- Sin políticas a propósito: nadie lee ni escribe la tabla
-- directo; la lectura pasa por el RPC (definer) y la escritura
-- es manual del dueño / rol de servicio.

-- ---------- Política de versiones (lectura pública) ----------
create or replace function public.app_version_policy()
returns jsonb
language sql stable security definer set search_path = public
as $$
  select jsonb_build_object(
    'min_code',    p.min_android_code,
    'latest_code', p.latest_android_code,
    'apk_url',     p.apk_url
  )
  from public.app_policy p
  where p.id = 1;
$$;
grant execute on function public.app_version_policy()
  to anon, authenticated;
