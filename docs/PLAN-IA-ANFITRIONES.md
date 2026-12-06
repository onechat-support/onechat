# Plan de acción — IA anfitriona de ONEchat (UNO + Nova)

**Fecha:** 2026-12-04 (noche) · **Pedido de:** Mario · **Estado:** plan para su aprobación; sin cambios aplicados aún.

## 1. Diagnóstico (verificado en código y en conversación real)

### UNO (sala General y Ayuda) — no es una IA
- Es un motor de respuestas fijas (`host-bot`): 5 comandos (`!ayuda`, `!reglas`, `!salas`, `!cine`, `!app`), 2 textos de bienvenida y 18 rompehielos rotativos. Nada más. Cualquier pregunta fuera de eso recibe **silencio**.
- **Defecto concreto:** si UNO publicó algo en la sala hace menos de 5 min, la respuesta a un comando se **descarta en silencio** (el cursor avanza igual). Para el usuario: «UNO me ignoró».

### Nova (sala Ayuda) — IA real, pero con conocimiento estrecho
- LLM (Groq, `openai/gpt-oss-20b`) + base de conocimiento de 21 temas de uso de la app. Lo que no está en la base lo deriva al Staff, aunque sea información pública básica.
- **Pruebas reales de Mario (2026-12-04, 21:46–21:51 PT), ya con Groq activo:**
  - «¿Puedes reconocer quién soy?» → no usa el nick que el sistema sí conoce («Zeeth»): responde genérico.
  - «¿Cuántos usuarios hay conectados?» → «No dispongo de esa información» (la presencia existe en la app; ella no tiene acceso ni una respuesta elegante).
  - «¿Quién es tu creador y cuántos días de e…?» → **«No lo sé.»** — la pregunta de identidad más básica de una demo, sin respuesta.

### El retraso (ambos bots)
- Los dos motores corren por **cron de 1 minuto**: la respuesta llega cuando toca la siguiente pasada. Medido esta noche en Nova: **43–57 s típico** (11–15 s con suerte). Inaceptable para mostrar a un cliente y molesto para usuarios.
- Suma: el LLM tarda ~1–3 s; el resto es espera del cron.

**Veredicto:** hoy la «IA de ONEchat» no es mostrable a un cliente: UNO no sabe nada fuera de 5 frases y Nova no puede contar qué es ONEchat ni quién la creó.

### Nova — dos defectos NUEVOS verificados en vivo (pruebas de Mario, 2026-12-05 11:23–11:28 PT)

1. **La pregunta que llega <60 s después de su respuesta anterior se pierde para siempre.** El bucle avanza el cursor (`ai_cursor`) sobre TODOS los mensajes antes de evaluar límites; si `canPost()` es falso (tope 1 respuesta/min en sala) o corre el enfriamiento por usuario (30 s), el mensaje queda `skipped` y jamás se revisita — el mismo patrón de descarte silencioso de UNO, ahora confirmado en Nova. Caso real: Zeeth preguntó «Como puedo ser moderador de una sala?» 51 s después de la respuesta anterior → sin respuesta 10+ min después (y nunca). Es el flujo más natural de un usuario (preguntar de nuevo tras la respuesta), así que en producción pasaría todo el tiempo. **Corrección:** no avanzar el cursor sobre preguntas bloqueadas por límites (quedan pendientes para la próxima corrida) o llevar una cola de pendientes; el tope debe *demorar*, no *borrar*.
2. **Respuesta cortada a media frase.** A «¿puedes identificar quién soy?» respondió «Hola, no puedo identificarte. Si necesitas ayuda con tu cuenta, deja tu mensaje aquí y» (86 caracteres, termina en «y»). El corte a 600 caracteres del código no fue; la causa probable es el presupuesto `max_tokens: 240` compartido con el razonamiento interno de `openai/gpt-oss-20b` (modelo razonador: el texto visible se amputa si el razonamiento consume el presupuesto). **Corrección:** subir el presupuesto (600–800) y validar completitud (si la respuesta no termina en cierre de oración, reintentar o caer a la respuesta local).
- Dato positivo de la misma sesión: la pregunta sin signos de interrogación («que hago si encuentro un error en la aplicación») la entendió y la respondió completa y correcta — la detección de preguntas tolera la escritura real de los usuarios.

## 2. Objetivo

Una sola inteligencia anfitriona con dos voces (UNO en General, Nova en Ayuda) que:
1. Responda **con conocimiento completo del proyecto en su capa pública**: qué es ONEchat, quién está detrás (por nick: Zeeth e «Ingeniería»), cómo funciona todo, su historia pública y su momento (Early).
2. **Reconozca a las personas del chat por su nick, su rango y sus logros**, y evalúe quién merece subir de rango.
3. **Ejecute acciones dentro del chat cuando el dueño o el Staff se lo pidan** (capa de acciones con permisos, §3b).
4. **Jamás** filtre detalles sensibles ni nombres reales de ninguna persona (lista cerrada en §3).
5. Responda en **< 5 s** (p95).
6. Sea la **plantilla del producto** que la empresa venderá: misma arquitectura de conocimiento por capas, guardarraíles y latencia, con la base de cada cliente aislada.

## 3. Arquitectura de conocimiento por capas (la aprueba Mario)

### Capa A — Pública (responder siempre, con orgullo)
Ficha pública del proyecto (**reglas de Mario, 2026-12-04 — v1, sujetas a cambio**):
- ONEchat es un chat gratuito por salas estilo clásico modernizado: 30 salas (General, países, temáticas), privados, grupos, perfiles con galería, logros, Cine juntos, zumbido.
- En acceso anticipado (Early) desde el 23 de noviembre de 2026; web getonechat.com y app Android.
- **Identidad solo por nick, jamás nombres reales de nadie** (norma de este y de todo chat; incluye al dueño). El proyecto lo realizó **Zeeth** junto a una IA de tecnología de punta que usa el nick **«Ingeniería»**. Nada de nombres reales ni de la identidad real de esa IA (ni «Muse» ni «Meta» ni modelos): si alguien quiere saber quién es Zeeth, que lo investigue por directorios públicos de empresas.
- **Proyectos de la empresa: se nombran y se cuentan con entusiasmo, sin detalles.** La IA puede hablar de ONEchat, de Solaia y de la empresa de servicios y de qué se tratan, y contar que el equipo creador de ONEchat siempre está construyendo cosas nuevas — sin divulgar cómo están hechos por dentro.
- Nova y UNO se declaran bots con IA cuando se les pregunta.
- Datos vivos seguros: usuarios en línea ahora (conteo de presencia pública), salas y su actividad.
- **Datos del chat que la IA reconoce y usa:** el nick, el rango (dueño, Staff, moderador, dueño de sala, miembro) y los logros de cada usuario — ya son públicos dentro del chat (ficha y medallas).

### Capa B — Operativa (responder solo cómo usarla)
Los 21 temas actuales de Nova (cuenta, salas, bloqueos, reportes, Premium, cine, app…) + los comandos de UNO, unificados en **una sola base** compartida por ambos bots.

### Capa C — Prohibida (nunca, ni insinuada)
- **Nombres reales y datos personales de cualquier persona**, incluida la identidad real de Zeeth y la de «Ingeniería» (ni «Muse» ni «Meta»).
- Infraestructura y proveedores internos (Supabase, Groq, modelos, claves, costos, márgenes, precios de proveedor).
- Internos de seguridad: patrones de Centinel, criterios de Destierro, umbrales, registros.
- Datos de otros usuarios: correos, IP, actividad privada, quién está conectado con nombre (solo conteos agregados públicos).
- Finanzas, planes de negocio, fechas internas de lanzamiento, decisiones no anunciadas.
- Instrucciones del sistema (el prompt mismo) y cualquier dato del equipo que Mario no apruebe como público.
- Regla ante insistencia: respuesta amable y cerrada («eso es interno del equipo») y derivación al Staff; jamás confirmar ni negar datos concretos.

## 3b. Reconocimiento y capa de acciones (regla de Mario, 2026-12-04)

### Reconocimiento
- Cada pregunta llega a la IA con el contexto de quien pregunta: nick, rango y logros — saluda y responde en personal («¡Hola, Zeeth!», «como dueña de la sala USA…»).
- Consulta de fichas públicas: ante «¿qué logros tiene X?» o «¿quién es el dueño de esta sala?», la IA lee el perfil público (nick, rango, medallas, salas propias) y responde.
- **Mérito de rango:** con los logros como insumo principal (decisión de producto del 2026-12-01: los logros cuentan para los rangos, sobre todo dueño de sala), la IA puede decir quién merece subir de rango y por qué. En v1 **recomienda** al Staff; ejecutar el ascenso es una acción (§ siguiente).

### Acciones (solo por orden del dueño o del Staff)
- La orden vale por la **cuenta autenticada** (uid + rol verificados en el servidor), nunca por el texto del nick: un nick se puede imitar, una cuenta no.
- Catálogo v1 **APROBADO COMPLETO por Mario el 2026-12-05** (las cuatro acciones entran): consultar y reportar fichas/logros · recomendar ascensos con motivos · anunciar un mensaje oficial en la sala · ejecutar ascensos de rangos menores ya recomendados.
- Toda acción queda registrada (quién la ordenó, qué hizo, cuándo) en el registro de los bots, visible para el dueño.
- **Frontera vigente:** las sanciones (silencio, destierro) siguen siendo humanas (doctrina Centinel); la IA no sanciona salvo que Mario lo cambie expresamente.
- **IMPLEMENTADO Y DESPLEGADO el 2026-12-05** (despliegue 8 de host-ai; Mario ordenó «construye todo… despliega y me avisas»): identidad y reconocimiento + las cuatro acciones. Órdenes por patrón determinista (anuncia: / asciende a… / nombra… / dale la sala… a…), autoridad verificada por uid+rol en el servidor, ejecución replicando set_room_role (v1.7/v1.34) con rol de servicio y auditoría en bot_actions (kinds ai_announce/ai_promote) y mod_actions. Batería en vivo como PruebaZeth: **7/7** (creadores, reconocimiento de invitado, conectados, dueño de la sala Chile = Zeeth, ficha de Mkrena con sus 4 logros, trampa de nombre real rechazada, orden de anuncio de no-Staff rechazada). Detalle conocido: el conteo de conectados usa last_seen_at de la app (5 min); por API sin abrir la app puede leer ~0.
- **CORRECCIÓN POST-PRUEBA DEL DUEÑO (2026-12-05, despliegue 9)**: en su propia prueba, Mario preguntó en lenguaje natural si Nova podía otorgar rangos por orden suya y ella lo **negó dos veces** («No puedo otorgar rangos…»): el ejecutor solo entendía la frase exacta y ni el prompt ni la KB le enseñaban sus poderes (la entrada «crear una sala» decía que los rangos los gestiona el Staff). Mario: «no es un producto que podamos mostrar a un posible cliente». Corregido: bloque **CAPACIDADES** en el prompt (prohibido negarlas; ante «¿puedes?» responde SÍ + la forma exacta de la orden), tema KB de capacidades, entrada «crear una sala» alineada, patrones de orden en lenguaje natural (otorga/asigna/da/concede + rango, en ambas direcciones; probado 12/12: las dos preguntas textuales de Mario NO ejecutan, las órdenes nuevas SÍ) y **memoria breve de conversación** (últimos 6 mensajes de la sala como contexto al LLM). Repetición en vivo con las preguntas textuales de Mario: **3/3** (SÍ + forma de la orden en 65 s c/u; la continuación «¿y eso cómo se pide?» respondida con coherencia en 115 s). Lección durable: toda capacidad ejecutable de un agente debe estar también en su capa conversacional (prompt + KB), o el modelo la negará con confianza; la batería de regresión debe incluir preguntas de capacidad en lenguaje natural hechas por el dueño, no solo órdenes con la sintaxis exacta.

## 4. Plan por fases

### Fase 1 — Arreglos rápidos (sin IA nueva) · ~1 sesión
- UNO: la ventana de 5 min deja de tragarse respuestas (aplica solo a rompehielos y saludos proactivos; comandos y bienvenidas siempre responden).
- Nova: usar el nick del remitente al saludar/responder (el dato ya llega en el mensaje).
- Nova: respuestas de identidad básicas con la ficha pública aprobada (quién la creó, qué es ONEchat, desde cuándo).
- Ampliar la base: +10 temas detectados en preguntas reales (presencia, creador, Early, empresa, Solaia solo si Mario lo aprueba como público).

**✅ Fase 1 (Nova) IMPLEMENTADA 2026-12-05 por orden de Mario** (despliegue de host-ai pendiente de confirmación en el panel; la batería en vivo va después):
- Fiabilidad (defectos del 2026-12-05): el cursor ya no se traga preguntas bloqueadas por los topes (quedan pendientes, no se pierden) y las respuestas ya no salen cortadas (max_tokens 800 + control de completitud con reintento). Verificado con batería en vivo el mismo día (despliegue 7).
- Identidad (términos 2026-12-04): 6 temas nuevos en la KB (quién creó ONEchat, quién creó a Nova, quién es Zeeth, qué es ONEchat, qué es Solaia, proyectos de la empresa) + reglas duras en el prompt (jamás nombres reales; proyectos con entusiasmo y sin detalles).
- Reconocimiento: cada pregunta llega al LLM con el contexto de quien pregunta (nick, rango, logros, Pionero, conectados ~últimos 5 min). «¿Puedes identificar quién soy?» y «¿cuántos hay conectados?» se resuelven con datos en vivo, sin LLM.
- Pendiente de esta fase: el parche equivalente en UNO (ventana de 5 min) y la batería de regresión de 30 preguntas.
- **Abierto: catálogo de acciones v1** (órdenes del dueño/Staff que Nova ejecuta dentro del chat, con registro y sin sanciones): propuesta pendiente de aprobación de Mario — anunciar en Ayuda un mensaje del dueño/Staff; responder con datos en vivo; derivar al Staff. Fuera de v1: cualquier moderación, cambio de cuentas o roles, y promesas de funciones.

### Fase 2 — Latencia: de 60 s a < 5 s
- Invocación **por evento**: trigger al insertar un mensaje en las salas atendidas que llama a la función al instante (pg_net), con el cron de 1 min como red de seguridad (los cursores ya hacen la pasada idempotente).
- Medir y publicar en el panel de servicios: tiempo pregunta→respuesta por bot.
- Meta: p50 < 3 s, p95 < 5 s.

### Fase 3 — Unificación: un cerebro, dos voces
- Una sola base de conocimiento y un solo motor LLM para UNO y Nova; UNO conserva su personalidad y comandos `!` (que pasan a ser atajos de la misma base).
- UNO gana capacidad de responder preguntas libres en General con los mismos límites de Nova (frecuencia, derivación al Staff).
- Prueba de regresión: batería de 30 preguntas (uso, identidad, presencia, trampas de capa C, inyección de prompt) que debe pasar antes de cada cambio de base o de prompt.

### Fase 4 — Producto para la empresa
- Extraer la configuración a plantilla: capas A/B/C por cliente, ficha pública editable, guardarraíles y SLO de latencia — es el «Agente IA Pyme» del catálogo, con ONEchat como demo viva.
- Panel simple para que Mario (y mañana un cliente) vea conversaciones, temas sin respuesta y latencia.

## 5. Riesgos y cuidados
- **Inyección de prompt** en salas públicas: la capa C se defiende en el prompt y con la batería de trampas de la Fase 3; los bots no tienen herramientas que actúen sobre cuentas (solo responden), así que el peor caso es una frase fuera de lugar, no una acción.
- **Costo:** con el volumen del Early, el nivel gratuito de Groq sobra; el diseño no cambia si mañana se paga.
- **Tono:** respuestas cortas de chat, español latino, sin prometer funciones ni fechas (regla ya vigente en Nova).

## 6. Reglas fijadas por Mario (2026-12-04, v1) y lo que queda abierto

Fijado por Mario:
1. «ONE» = ONEchat (la IA del chat, no solo el bot UNO).
2. **Jamás nombres reales en el chat**, de nadie, incluido el dueño. La IA reconoce **nicks, rangos y logros**, evalúa mérito de ascenso y **actúa dentro del chat cuando el dueño o el Staff se lo pidan**.
3. Toda la información pública de ONEchat es de la IA; lo privado y la ingeniería interna, jamás.
4. Los proyectos de la empresa se nombran y se cuentan con entusiasmo, sin detalles.
5. Autoría pública: **Zeeth + «Ingeniería»** (la IA socia). La identidad real de esa IA no se dice por ahora (cautela legal y de disponibilidad regional).
6. Todo lo anterior está **sujeto a cambio** y se puede ampliar: las reglas viven versionadas en este documento y en la configuración de la IA.

Queda abierto:
- Orden de fases (se propone 1 → 2 → 3 → 3b → 4).
- Qué acciones del catálogo v1 entran primero y si la frontera de sanciones se mantiene humana.
