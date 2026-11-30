# ONEchat — «Mi cuenta» en la web (pedido del dueño 2026-11-28)

Quien quiere iniciar sesión pero no chatear puede quedarse
navegando con su cuenta solo en la web: desde su página de
cuenta edita su bio y sube fotos a su Galería, y en el futuro
podrá publicar en el foro y usar las funciones nuevas de la
página. La misma cuenta sirve en el chat.

## Qué se construyó (solo web, sin migración)

**No hizo falta tocar la base de datos**: la bio ya existía
en `profiles.bio` (con su permiso de lectura en el grant por
columnas v1.20 y en `profileColumns`), la app ya la edita
(`updateMyProfile`) y la muestra en la ficha y en la página
pública; la Galería ya tenía sus políticas de inserción y
borrado propios y el límite de 3 fotos gratis.

- **Nueva página `web/cuenta.html`** (`getonechat.com/cuenta.html`,
  `noindex` como Eliminar cuenta):
  - Sin sesión: formulario de inicio de sesión con
    **nickname o correo** + contraseña (el nickname se
    resuelve con la misma función `login-with-nickname`
    del chat, que devuelve la sesión sin exponer el correo),
    con enlaces a Registrarse y al chat de invitado.
  - Con sesión: panel de la cuenta con nickname y tipo de
    cuenta; botón «Entrar al chat» y «Cerrar sesión».
  - **Foto principal** (`profiles.photo_url`): subir/cambiar
    (con la misma conversión a JPEG de la Galería; al cambiarla
    se borra el archivo anterior) y elegir una foto de la
    Galería como principal. No ocupa cupo de la Galería.
  - **Bio**: editor (máx. 160 caracteres, igual que en la
    app) que guarda con `PATCH profiles` como el propio
    usuario; se ve al instante en su ficha del chat y en su
    página pública.
  - **Galería**: fotos actuales con botón de eliminar, y
    subida con conversión a JPEG en el navegador (máx. 1600 px,
    calidad 0.85 — el mismo arreglo que la app para las fotos
    de iPhone/HEIC). La subida va al bucket `gallery` en la
    carpeta propia del usuario y la fila a `gallery_photos`
    (límite del servidor: 3 fotos gratis, Premium ilimitado).
  - **Foro**: tarjeta «llega pronto» (W3) como marcador de
    lo que vendrá en esta misma página.
- **Botón de cuenta en el menú** de portada, Comunidad,
  Registro, Eliminar cuenta, páginas de usuario (u.html) y
  la propia Cuenta: dice «Iniciar sesión» y, si ya hay una
  sesión real en el navegador, muestra «Mi cuenta · <nick>»
  (rutina en `assets/site.js`; la sesión anónima de lectura
  del sitio NO cuenta como sesión).
- La sesión de la cuenta se guarda en el navegador y se
  comparte con el chat (mismo proyecto); la página distingue
  la sesión anónima de lectura del sitio de la sesión real.

## Verificación (antes de publicar)

- Sintaxis de los dos scripts de la página comprobada con
  Node (`node --check`); todos los ids que usa el JS existen
  en el HTML; los tres formularios presentes.
- Las llamadas que hace la página son las mismas que la app
  usa a diario y que las políticas permiten: inicio de sesión,
  `PATCH profiles` propio, subida al bucket propio,
  inserción/borrado propios en `gallery_photos`.
- **Pendiente tras publicar**: prueba en vivo con una cuenta
  real (entrar en Mi cuenta → guardar bio → subir una foto →
  comprobar que se ve en la ficha del chat y en la página
  pública), igual que se hizo con el registro web en v1.29.

## Verificación (2026-11-28, en vivo)
- `cuenta.html` publicada (HTTP 200) en el sitio (commit
  93dd665, 114 archivos).
- Con la cuenta de prueba ZethRegistro, por las mismas vías
  que usa la página: login por nickname OK; lectura de
  perfil OK; **edición de bio verificada** (PATCH sin
  `return=representation` — con esa cabecera el UPDATE cae en
  la trampa `RETURNING *` de los grants por columna v1.20 y
  falla; supabase-js no la manda, así que la página no se ve
  afectada) y bio restaurada a su valor original; subida de
  foto al bucket + fila en `gallery_photos` OK; borrado de
  fila y objeto OK (la cuenta quedó sin fotos de prueba).
