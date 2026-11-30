# ONEchat — APK Android y compuerta de versiones

Documento operativo (2026-11-30). La APK de descarga directa
es la vía de prueba en móviles reales antes de Play Store.

## La compuerta de versión mínima (v1.30)

**Para qué:** que ningún usuario entre con una APK vieja
cuando un cambio lo exige. La actualización es obligatoria
ANTES del login, no un aviso ignorable.

**Cómo funciona:**

- El servidor guarda la política en UNA fila (`app_policy`,
  id = 1) y la expone por el RPC público `app_version_policy()`
  (migración `supabase/schema_v1_30_version_gate.sql`):
  `{min_code, latest_code, apk_url}`.
- Al arrancar, SOLO la app nativa (Android) lee su propio
  versionCode (`package_info_plus`) y la política
  (`lib/version_gate.dart`, enganchado en `SessionGate`):
  - propio < `min_code` → pantalla bloqueante «Actualización
    obligatoria» con el botón «ACTUALIZAR AHORA», que abre
    `apk_url` en el navegador. Sin acceso hasta actualizar.
  - `min_code` ≤ propio < `latest_code` → aviso suave
    (SnackBar descartable, una vez por sesión).
  - **Fail-open:** si la política no se puede leer (sin
    conexión, error, timeout de 6 s), la app deja entrar.
    La compuerta nunca encierra a nadie por un fallo de red.
- En **web la comprobación no corre**: la web siempre ejecuta
  la última versión publicada, no hay nada que forzar.

**Valores iniciales:** `min_code = 2`, `latest_code = 3`.
La APK interna de prueba (code 2) no queda bloqueada; la
primera pública es la code 3 (v2026.11.30.1).

**Cómo subir el mínimo (forzar una actualización):**
desde el editor SQL de Supabase, con la sesión del proyecto:

```sql
update public.app_policy
set min_android_code = 4, latest_android_code = 4, updated_at = now()
where id = 1;
```

(ajustar a los códigos de la APK nueva ya publicada). Para
solo avisar sin obligar, subir únicamente `latest_android_code`.

## Cómo publicar una APK nueva

1. Subir la versión: `pubspec.yaml` → `version: AAAA.MM.DD+CODE`
   (pub exige semver de 3 segmentos; el nombre visible de 4
   segmentos se pasa al compilar) y `AppConfig.appVersion`
   en `lib/config.dart` con el nombre completo (p. ej.
   `2026.11.30.1`).
2. Compilar:
   `source ~/dev/android-env.sh` y
   `flutter build apk --release --build-name=2026.11.30.1 --build-number=3`
   (build-name/build-number = nombre visible y versionCode).
   La firma sale de `android/key.properties` → keystore en
   `~/workspace/projects/onechat/.signing/` (¡respaldarlo! sin
   él ninguna actualización se instala encima).
3. Crear la Release en GitHub (`onechat-support/onechat`) con
   el archivo renombrado a `onechat.apk`: la URL estable
   `https://github.com/onechat-support/onechat/releases/latest/download/onechat.apk`
   es a la que apuntan el botón de la compuerta, el QR y la
   página de descarga — no cambia nunca.
4. Actualizar `web/descargar.html` (versión y tamaño) y
   republicar el sitio cuando Mario lo apruebe.
5. Si la actualización debe ser obligatoria, subir
   `min_android_code` (SQL de arriba) DESPUÉS de que la
   Release esté en línea.

## Capacidades nativas (fx_io / web_links_io / device_identity_io)

Tras imports condicionales (`dart.library.io`), sin tocar la
web: fotos con `image_picker` (máx. 1600 px, calidad 85),
enlaces externos con `url_launcher`, sonidos con
`audioplayers`, vibración con `vibration`, wakelock con
`wakelock_plus`, identidad de dispositivo persistente en
`shared_preferences`, y YouTube/Cine juntos con
`youtube_player_iframe` (la sincronización de Cine no lee la
posición del reproductor: la calcula del estado compartido,
así que los comandos play/pause/seek/unMute bastan).

## Entorno de compilación Android (esta VM)

- Toolchain en `~/dev/`; entorno listo en `~/dev/android-env.sh`
  (**JAVA_HOME = JDK 21**: el lint de AGP 9.3 al analizar
  `image_picker_android` usa APIs de Java 21 y revienta con
  JDK 17).
- El proxy de salida intercepta TLS y su CA **rota entre
  sesiones**: si Gradle falla con «PKIX path validation
  failed / signature check failed», reimportar la CA vigente
  (`/usr/local/share/ca-certificates/hatch-egress-ca.crt`) en
  los `cacerts` de AMBOS JDK y actualizar la contraseña del
  proxy en `~/.gradle/gradle.properties` con la del entorno
  (`https_proxy`). Las conexiones Java van forzadas a IPv4
  (`-Djava.net.preferIPv4Stack=true`, ya en el env).
