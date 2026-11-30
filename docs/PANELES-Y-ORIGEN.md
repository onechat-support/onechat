# ONEchat — Paneles de control y origen de visitas (v1.29)

Pedido del dueño (2026-11-28). Publicado en app **v2026.11.28.1**
(ambas rutas verificadas) y en el sitio oficial el mismo día.

## 1) Contador de visitas por origen

Cada conexión al chat y cada visita a las páginas del sitio
quedan registradas con su **origen**: Instagram, Buscadores
(Google, Bing, DuckDuckGo, Yahoo…), Facebook, WhatsApp,
TikTok, YouTube, X, Publicidad, Directo, Interno u Otros.

- **Cómo se detecta**: mandan los parámetros UTM del enlace
  (p. ej. `?utm_source=instagram`); si no hay UTM, se usa el
  *referrer* del navegador (l.instagram.com → Instagram,
  google.* → Buscadores). Sin ninguna señal: «Directo».
- **Chat**: la app declara referrer y dirección de entrada en
  `log-visit` (v4); el servidor clasifica y guarda `source` y
  `referrer` en `connection_log`. Las conexiones anteriores a
  v1.29 figuran como «Sin datos» en los gráficos.
- **Sitio web**: las páginas (portada, comunidad, registro…)
  avisan a la función pública `log-web-visit`, que guarda la
  visita en la tabla `web_visits` (página, origen, referrer;
  **sin IP ni datos personales**).
- Consejo: para medir campañas, publicar los enlaces con UTM
  (p. ej. la bio de Instagram ya enlaza a getonechat.com; si se
  quiere precisión total, usar
  `https://getonechat.com/?utm_source=instagram`).

## 2) Registro desde la web, vinculado al chat

- Nueva página **https://getonechat.com/registro.html**:
  nickname + correo + contraseña. Crea la cuenta con el mismo
  sistema de la app (Supabase Auth, nickname en los datos de la
  cuenta y confirmación por correo con destino al chat).
- Al confirmar el correo y entrar al chat (con nickname o
  correo y contraseña), el nickname queda reservado y la
  cuenta es la misma que usaría registrándose en la app.
- Enlaces «Registrarse» agregados a la navegación de la
  portada, Comunidad y Eliminar cuenta; página incluida en el
  sitemap.

## 3) Paneles en la app (pestaña Status → «Panel de control»)

El servidor (RPC `dashboard_*`, migración v1.29) verifica el
rol de quien llama y devuelve solo agregados: **ningún panel
expone IP ni correos**.

### Panel global — solo Staff y dueño de la plataforma
- Usuarios: total, registrados, invitados, nuevos (7 días).
- Conexiones: hoy, 7 días, gráfico por día (14 días).
- **Orígenes**: conexiones al chat por origen (7 días),
  visitas al sitio por origen y páginas más visitadas.
- Países de las conexiones (7 días).
- Moderación: acciones (7 días), Destierros activos,
  reportes pendientes.

### Panel de sala — dueño de la sala, sus moderadores y Staff
Entrada: desde el Panel de control (lista de salas del
usuario) o desde la propia sala (icono de panel junto al de
moderación, visible solo para quien puede moderar esa sala).
- Mensajes de la sala (últimas 3 h; el historial de mensajes
  se purga cada 3 h por diseño) y miembros registrados.
- **Equipo de moderación y ranking**: ordenado por acciones
  de moderación de los últimos 7 días; por moderador se ve
  acciones (7 días y total), conexiones (7 días), días activo
  y última conexión.
- **Conexiones del equipo hoy**: cuántas veces entró cada
  moderador hoy, su primera y su última conexión del día.
  (ONEchat registra cada entrada; no mide duración de sesión,
  por eso se muestra primera/última conexión y no «horas».)
- Sancionados ahora (silenciados y baneados de la sala).
- **Historial de moderación de la sala** (últimas 40 acciones:
  quién, qué acción, a quién, cuándo y detalle).
- Alcance: un moderador ve SOLO las salas donde modera; un
  dueño de sala, solo las suyas; el Staff/dueño global, todas.

## Verificación (2026-11-28)
- Migración aplicada sin errores; las 4 funciones existen.
- `log-web-visit`: pruebas reales devolvieron instagram
  (UTM), buscadores (referrer Google) y directo. Quedaron 3
  visitas de prueba con página `/__prueba__` en `web_visits`.
- `log-visit` v4: conexión de PruebaZeth con referrer de
  Instagram quedó registrada con origen `instagram`.
- Permisos: un usuario común recibe `forbidden` en el panel
  global y en paneles de sala ajenos; su lista de salas sale
  vacía. Como Zeeth (dueño), el panel global devolvió los
  datos reales (39 usuarios, 81 conexiones en 7 días) y el
  panel de la sala Ayuda respondió con alcance global.
