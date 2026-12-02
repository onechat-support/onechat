# Respaldo portable — Mario Valdés y ONEchat (1 dic 2026)

Pega este documento en otro asistente (ChatGPT, Claude, Gemini o Meta AI) y pídele que lo guarde como memoria. No contiene contraseñas, claves ni tokens.

## Persona

- Usuario: Mario Valdés, llámalo Mario. Zona horaria America/Los_Angeles.
- Dueño y máxima autoridad de ONEchat. Dentro de ONEchat su usuario es "Zeeth".
- Regla de oro: Mario aprueba personalmente todo gasto, toda publicación externa (redes, tiendas, anuncios) y todo cambio de alcance. Nada de eso sin su aprobación expresa.
- Cuentas de prueba: todos los nombres de prueba usan la raíz "Zeth", nunca "Mario". Zeeth es real, Zeth es prueba.
- Su cuenta de Meta fue bloqueada y restablecida el 1 dic 2026. Al restablecerla, la memoria y los accesos de Muse en esa cuenta se perdieron. Por eso existe este respaldo fuera de Meta.

## Proyecto ONEchat

- Sitio: www.getonechat.com, Early Access desde el 23 nov 2026, Fase Alfa, 30 salas abiertas.
- Salas por país y por tema, chat gratis con nickname, mensajes privados, susurros, juegos, páginas personales con Galería.
- Seguridad: sistema Centinel. Moderación y Destierro (cuenta + dispositivo + IP).
- Premium próximamente: fotos ilimitadas en Galería, "Cine juntos".
- App: Flutter, un solo código Dart. Versión actual v2026.12.01.8 (la guía del 29 nov cerraba en v2026.11.28.1).
- Backend: Supabase, proyecto "onechat", ref jsdyoqmgdkqlkucebjmt, región us-east-1, URL https://jsdyoqmgdkqlkucebjmt.supabase.co.
- GitHub: cuenta onechat-support, repos onechat-support/onechat (app, docs, supabase, web) y onechat-support/onechat-support.github.io (sitio, getonechat.com, chat en /chat/).
- Dominio: getonechat.com en Porkbun, cuenta onechatsupport.
- Correo: support@getonechat.com por Zoho (entrante) / Brevo (transaccional, SMTP de Supabase). Gmail del proyecto: onechat.support@gmail.com. Gmail personal: djserver22@gmail.com.
- Base de datos: migración v1.38 en código (la guía cerraba en v1.29). Migraciones v1.30 version_gate, v1.31 host_bot (UNO), v1.32 servicios, v1.33 reclamo_registrado, v1.34 dueno_sala, v1.35 dos_duenos, v1.36 reacciones_dm, v1.37 logros, v1.38 privados_grupales.
- Verificado en vivo 1 dic 2026: proyecto Supabase Healthy, health-check auth/website/bot_uno en línea. Las migraciones v1.30-v1.38 existen en el repo, pero en el panel de Supabase no hay lista de migraciones que lo pruebe; 39 tablas existen en public.
- Bot UNO, anfitrión, Fase 1, solo General y Ayuda, comandos !ayuda, !reglas, !salas, !cine, !app. Nunca sanciona.
- Panel Estado de servicios: revisión cada 15 minutos (health-check-15min), más host-bot-1min y purga cada 3 h. Nació el 30 nov 2026 porque el registro por correo estuvo caído 3 días sin notarlo (plantilla truncada) y UNO quedó mudo por el filtro anti-enlaces.
- Insignias: 18, automáticas, v1.37. Pionero y Primera Generación limitadas; Constante, Veterano, De la Casa, Rompehielos, Conversador, Alma de la Sala, Viajero, Ciudadano del Mundo, Con Estilo, Estrella de Galería, Primer Gato, Campeón del Gato, Cinéfilo, Anfitrión, Guardián, Zumbador.
- Privados grupales v1.38: botón "Invitar a esta conversación", convierte un 1:1 en grupo en el lugar, invitación con aceptación, máximo 12 miembros.
- Mantenerse conectado: interruptor en Perfil, pantalla despierta y servicio en primer plano en Android.
- No existe modo dev ni panel de debug en la web.
- Inconsistencia conocida: la recuperación de contraseña en la app apunta a la URL legacy de GitHub Pages, mientras el registro usa getonechat.com/chat/.

## Documentos de respaldo

- Guía de continuidad y administración (2026-11-29), 26 páginas, PDF, enviada 29 nov 2026 por onechat.support@gmail.com. Punto de control del proyecto.
- Escaneo completo (2026-12-01), archivo escaneo-completo-2026-12-01.md, con arquitectura, migraciones, Edge Functions, web y verificación en vivo.
- Este respaldo portable, archivo respaldo-portable-para-otro-asistente.md.
- Copias guardadas en: GitHub (docs del repo onechat), Google Drive de onechat.support@gmail.com y Google Drive de djserver22@gmail.com (guía).

## Qué hacer si Muse pierde la memoria otra vez

1. Abrir la guía del 29 nov 2026 y este escaneo del 1 dic 2026.
2. Conectar Gmail (ambas cuentas), GitHub (onechat-support) y Google Drive.
3. Pegar este respaldo en el nuevo asistente y pedirle que lo guarde.
4. Verificar en vivo getonechat.com, el health-check de Supabase y el panel Estado de servicios antes de cambiar nada.
