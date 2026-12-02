# «Mantenerse conectado» — v2026.12.01.8

Pedido de Mario (2026-12-01): al usar la app, su teléfono entraba en
stand by al dejar de escribir en el chat y la conexión se cortaba al
cambiar de app. Quería un interruptor «Mantenerse conectado» que
mantenga el teléfono activo y la conexión viva, y preguntó si eso
era posible también en la web.

## Qué es

Un interruptor en la pestaña **Perfil**, sección «Conexión»:

- Es una preferencia **del aparato** (SharedPreferences, clave
  `keep_connected`), no del perfil: el que se duerme es el teléfono,
  no la cuenta. Vale igual para registrados e invitados y **arranca
  apagada**.
- El controlador vive en `app/lib/keep_connected.dart`
  (`keepConnected`, `initKeepConnected()`, `setKeepConnected()`) y se
  inicializa en `main()` antes de `runApp`: si la preferencia quedó
  encendida, sus efectos vuelven solos al abrir la app.

## Qué hace al activarse

1. **Pantalla despierta en toda la app** mientras la app está
   abierta. El controlador central es ahora el **único dueño del
   wakelock**: antes `chat_page.dart` y `dm_pages.dart` lo encendían
   en `initState` y lo apagaban en `dispose`, y se pisaban entre sí
   (al salir de un privado se apagaba la pantalla aunque la sala
   siguiera abierta detrás). Esas llamadas por pantalla se
   retiraron.
2. **Solo Android — servicio en primer plano**
   (`flutter_foreground_task` ^9.2.0, tipo `remoteMessaging`): con el
   servicio vivo, Android no duerme el proceso al cambiar de app y la
   conexión en tiempo real de Supabase sigue abierta. Android obliga
   a mostrar una **notificación fija discreta «ONEchat · Conectado»**
   (canal de importancia baja, sin sonido). Al activar se pide el
   permiso de notificaciones de Android 13+. El servicio tiene
   `stopWithTask`: cambiar de app **no** lo detiene, pero si el
   usuario retira la app de «recientes», se apaga. La implementación
   vive en `fx_io.dart` (`setForegroundConnected`), tras el import
   condicional de `fx.dart`, para que web e iOS no carguen el plugin.
3. **Web**: la parte web es solo la pantalla despierta (Wake Lock API)
   mientras la pestaña es **visible**. El navegador suelta el
   WakeLock al ocultar la pestaña; `fx_web.dart` lo vuelve a pedir
   automáticamente al volver a verla si el ajuste sigue activo.

## Límites honestos (dichos en el propio texto del ajuste)

- **Web**: ningún navegador garantiza la conexión con la pestaña
  oculta — puede dormirla y cortar el tiempo real. Al volver, la app
  se reconecta sola (comportamiento que ya existía). El interruptor
  en web mantiene la pantalla encendida con la pestaña visible, nada
  más.
- **Batería**: pantalla encendida + proceso vivo + CPU/Wi-Fi
  despiertos en Android consumen más batería. El subtítulo del
  interruptor lo advierte.
- **iOS nativo**: no existe un equivalente al servicio en primer
  plano de Android; en iOS la función se reduce a la pantalla
  despierta con la app abierta.

## Android / APK

- Manifiesto: permiso `FOREGROUND_SERVICE_REMOTE_MESSAGING` y la
  declaración del servicio `ForegroundService` del plugin con
  `foregroundServiceType="remoteMessaging"` (el plugin aporta
  `FOREGROUND_SERVICE` y `POST_NOTIFICATIONS`).
- APK **versionCode 4** (`--build-name 2026.12.01.8
  --build-number 4`), firmada con el keystore del proyecto
  (certificado SHA-256
  85d81f2b…4797927, el mismo de la v2026.11.30.1).
- La subida del APK a GitHub Releases y el ajuste de `app_policy`
  en la base de datos los hace el agente principal, no esta
  construcción.

## Cómo se probó

- `flutter analyze`: 0 errores (solo 16 avisos `info` de estilo
  preexistentes).
- Compilación web de producción en las dos rutas (`/onechat/` y
  `/chat/`) y verificación en vivo de que `main.dart.js` contiene
  `2026.12.01.8` en ambas.
- Compilación del APK release y verificación de firma con
  `apksigner` (mismo certificado que la versión anterior).
- La prueba del servicio en un teléfono real (activar el
  interruptor, cambiar de app, comprobar la notificación fija y que
  los mensajes siguen llegando) queda pendiente del aparato de
  Mario: no hay dispositivo Android físico en el entorno de
  construcción.
