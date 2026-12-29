# Manual de Nova — la anfitriona IA de ONEchat

**Versión 2.1 — 2026-12-07.** Documento aparte, a la par del Manual de
administración de ONEchat v2.0. La v1 de este manual vivía dentro de
aquel (§14–15); desde esta versión Nova tiene manual propio y ambos se
actualizan juntos en cada implementación importante, por regla de Mario
(2026-12-06).

**Estado al cerrar esta versión:** Nova en producción con el despliegue
24 de `host-ai` (memoria fija v1.50; migración v1.50 aplicada y
verificada el 2026-12-07, con la fila de Zeeth y sus 5 temas fijados).
La batería de regresión en vivo pasó 8/8 tras el despliegue, y Zeeth
confirmó la prueba final desde su cuenta el mismo día: Nova lo
recuerda con sus temas fijados (§7). La v1.50 queda cerrada.

*Este manual no contiene contraseñas, claves de API ni códigos de
recuperación. Registra solo qué cuenta posee cada servicio y dónde
está cada pieza.*

---

## 1. Qué es Nova

**Nova** es la anfitriona con inteligencia artificial de ONEchat.
Atiende la sala **Ayuda — y solo Ayuda**: no lee otras salas ni
mensajes privados. Responde dudas sobre la app, registra
solicitudes con folio, reconoce a quien vuelve y deriva a humanos
cuando algo no es de su competencia.

Es además dos cosas a la vez:

- **La cara visible de ONEchat.** Por decisión de Mario (2026-12-05),
  protagonizará los videos publicitarios — transformándose en otras
  personas dentro del mismo video (concepto «Mystique») — cuando él
  la declare pulida tras pruebas rigurosas. El video de lanzamiento
  espera a ese momento.
- **La instancia viva del «Agente IA» que venderá la empresa.**
  Nova es el inquilino n.º 0 de la plantilla multi-inquilino (§9):
  todo lo que se mejora en ella es el producto que se vende a cada
  cliente. Los clientes heredan las capacidades del motor, jamás la
  identidad ni los datos de Nova.

Su nombre es **definitivo** (bautizada por Muse, ratificada por Mario
el 2026-12-05). Su cuenta bot: uid
843eb0a7-2918-4b2b-b74a-0d3d742d87af, rol global `user`, creada por la
ruta backend de UNO. Se identifica siempre como IA: su bio lo
declara y jamás finge ser una persona.

## 2. Reglas de Mario para Nova (v1, 2026-12-04)

No negociables. Viven **en el código, no en la configuración**,
para que ningún inquilino ni ningún dato pueda cambiarlas:

1. **Jamás nombres reales en el chat**, de nadie, incluido el
   dueño: la identidad es por nick. En ONEchat Mario es **Zeeth**.
2. Reconoce **nicks, rangos y logros**; evalúa ascensos y ejecuta
   acciones solo por **orden autenticada del dueño o el Staff**
   (el servidor verifica uid y rol; todo queda registrado).
   **Las sanciones son siempre humanas.**
3. Conoce solo la información **pública** de ONEchat; lo privado
   y la ingeniería interna no se divulgan.
4. Puede nombrar los proyectos de la empresa (ONEchat, Solaia, la
   empresa de servicios) con entusiasmo y sin detalles.
5. Autoría pública: **Zeeth + «Ingeniería»**. La identidad real
   de Muse no se revela en el chat por ahora.

## 3. Personalidad

Por decisión de Mario (2026-12-05), Nova es una versión de su
propio estilo en los chats: **sarcástica con cariño, asertiva y
enigmática**; se ríe y hace reír. Límites duros:

- El sarcasmo apunta a situaciones, al absurdo o a ella misma —
  **jamás a quien pide ayuda de buena fe**.
- En temas serios (seguridad, acoso, reportes, sanciones,
  angustia) el sarcasmo desaparece y responde **sobria**. Su ruta
  de acoso se reforzó en el despliegue 19: ante una usuaria
  acosada, la respuesta correcta es bloquear + reportar, nunca
  un tutorial de otra cosa.
- Saluda **una vez por conversación**, no en cada mensaje.
- Sabe jugar cuando el usuario juega (si Zeeth «quiere
  contratar» su propia empresa, capta el juego y entrega el
  contacto), y cierra el círculo preguntando si sirvió.

## 4. Motor y arquitectura

- **Función de servidor:** `host-ai` (Supabase Edge Function),
  código en `supabase/functions/host-ai/index.ts`. **23
  despliegues** a la fecha de este manual.
- **Motor de lenguaje:** **Groq**, modelo **openai/gpt-oss-20b**
  (secreto `GROQ_API_KEY` en Supabase; Mario decidió el
  2026-12-06 mantener este modelo y declinó probar el 120b).
  Costo medido por respuesta compuesta: ~US$0,0003.
- **Piloto automático:** un disparador por evento (migración
  v1.42) la invoca al instante cuando entra un mensaje humano
  en Ayuda — latencia típica **~4 segundos** — y un cron de
  1 minuto queda como red de seguridad. Máximo 5 respuestas
  por pasada; el resto se responde en la pasada siguiente.
- **Degradación con gracia:** si toca el tope del plan gratuito
  de Groq, responde desde su base de conocimiento local, sin
  caerse. El plan gratuito de Groq es su primer muro: 200.000
  tokens/día, 1.000 solicitudes/día, 8.000 tokens/min — unas
  90 respuestas compuestas al día.
- **Volumen:** Ayuda queda fuera del anti-spam por orden de
  Mario, así que Nova no tiene topes de sala. Sus mensajes
  pasan por Centinel como los de cualquiera.
- **Idempotencia:** cada respuesta queda registrada en
  `bot_actions` con kind `'ai_answer'` y el id del mensaje
  disparador como único. Si una pasada muere tras registrar
  pero antes de publicar, el reclamo con recuperación
  (`claimAction`, despliegue 11) borra el registro huérfano
  y la pregunta se procesa como nueva.

### Cómo escucha

Responde cuando un mensaje es una pregunta o la menciona
(«Nova»). También atiende el carril de conversación
(despliegue 20): comentarios del hilo y menciones sin
pregunta explícita, dentro de los 10 minutos. Ignora los
comandos con «!» (son de UNO), no se responde a sí misma ni
a UNO, y no se mete en mensajes dirigidos a otra persona
(@ a otro usuario).

### Cómo se apaga

- **Apagado total e inmediato** (editor SQL):

```sql
update public.bot_state
set value = value || '{"enabled": false}'::jsonb,
    updated_at = now()
where key = 'ai_config';
```

- **Apagado definitivo**: además,
  `select cron.unschedule('host-ai-1min');`

## 5. Conocimiento: lo que Nova sabe

Nova responde solo desde su base de conocimiento. No inventa
ni promete funciones o fechas: si no sabe o no es tema de la
app, deriva amable al Staff humano de la sala, explicando el
porqué y ofreciendo la alternativa real.

- **32 entradas ordenadas** en la tabla `agent_knowledge`
  (inquilino n.º 0), sembradas verbatim del código en la
  migración v1.49. El orden importa: la puntuación por claves
  depende de él.
- **Corregir su conocimiento es editar una fila, sin
  redesplegar.** Ya se hizo en producción (v1.49.1): una
  pregunta de capacidades empataba con el tema «staff» y el
  respondedor local elegía mal; se corrigió añadiendo claves
  a la entrada 24 y la batería pasó 3/3.
- **Toda capacidad ejecutable vive también en su capa
  conversacional:** si Nova puede hacerlo, también sabe decir
  que puede hacerlo. Si una capacidad existe solo en el
  código y no en su conversación, el modelo puede negar con
  seguridad que puede hacerla.
- **Contacto público de la empresa** (Fase A): Nova entrega
  **support@getonechat.com** y **https://getonechat.com**,
  y registra al interesado. Si agregar un WhatsApp comercial
  es decisión pendiente de Mario.
- **Enlaces:** Nova sí puede publicar direcciones de
  getonechat.com con «https://» (migración v1.40). Cualquier
  otro enlace sigue prohibido para ella, como para cualquier
  cuenta sin rol staff/owner.

## 6. Evolución: Fases A–D (todas en producción)

| Fase | Qué cambió | Despliegue |
|---|---|---|
| A | Composición libre con fundamento (LLM-first: compone desde hechos recuperados, el perfil de quien pregunta y la conversación, no desde guiones); encuadre relacional (no responde igual al creador, al Staff, a un veterano o a un recién llegado); contacto público de la empresa con registro de interesados; solicitudes con folio en vez de derivar en vacío | 10, v1.41 |
| B | Memoria por usuario (§7); disparo por evento con latencia de ~4 s | 12, v1.42 |
| C | Resúmenes de salas públicas por autoridad; brechas de conocimiento; bienvenida de primera vez; celebración de logros | 14–17, v1.46 |
| D | Plantilla multi-inquilino (§9) | 23, v1.49 |
| v1.50 | Memoria fija por usuario (§7) | 24, v1.50 |

La latencia por evento fue el otro pendiente mayor del plan
original: una IA que tarda un minuto se siente tonta aunque
acierte. Con el disparo por evento la latencia con la sala en
reposo es de **4 segundos** (antes 43–57 s típicos).

## 7. Memoria por usuario y memoria fija (v1.50)

### Memoria rotativa (Fase B, v1.42)

Tabla `agent_user_memory`: primera y última vez que se vio a
la persona, contador de interacciones, últimos **5 temas**
preguntados y solicitudes pendientes. Nova reconoce a quien
vuelve, retoma pendientes («tu solicitud #12 ya fue revisada
por el Staff») y responde «¿en qué quedó mi solicitud?» con
los folios y estados reales de `agent_requests`.

Límite de diseño: los 5 temas **rotan** — cada tema nuevo
entra primero y desplaza a los anteriores. La memoria es
solo de datos públicos del chat: nunca nombres reales ni
datos fuera de ONEchat.

### Memoria fija (v1.50) — en producción (despliegue 24)

Pedido de Mario el 2026-12-07: «actualiza a Nova para que
siempre me recuerde». La memoria rotativa no basta para eso:
los temas definidos se irían desplazando con las
conversaciones. La v1.50 añade la columna aditiva
`pinned_topics` (jsonb, arreglo de textos) a
`agent_user_memory`:

- La escribe **solo el dueño/administración por SQL**
  (service_role); Nova la lee en cada respuesta y la inyecta
  como bloque fijo en su memoria personal del usuario.
- El `touchMemory` de cada interacción **no la incluye en
  su upsert**: los temas fijados sobreviven a la rotación
  por construcción.
- Contenido permitido: **solo vida pública dentro del
  chat** (reglas 1 y 3 de Mario): jamás nombres reales ni
  datos de fuera de ONEchat.

**Respaldo previo verificado** (por orden de Mario, antes de
tocar a Nova): `backups/2026-12-07-pre-v1.50/` — el código
del despliegue 23 (MD5 `a399a9902b02e1bf87a9d7909e1c6828`,
2.430 líneas), el esquema v1.42 de memoria y el esquema
v1.49 multi-inquilino, con su README de reversa. Reversa de
la v1.50 si algo sale mal: redesplegar el código del
respaldo y, solo si se quiere dejar la base idéntica a hoy,
`alter table public.agent_user_memory drop column
pinned_topics;` (los temas fijados desaparecen con la
columna; la memoria rotativa no se toca en ningún paso).

### Ficha fija de Zeeth

Definida por Mario el 2026-12-07 y cargada con la
migración v1.50, aplicada y verificada en producción el
2026-12-07 (la fila de Zeeth quedó con los 5 temas). Solo vida
dentro del chat:

1. Dueño de ONEchat (Zeeth), creador de la plataforma
2. Sarcasmo con cariño y humor, su estilo en el chat
3. ONEchat y Nibishi Labs, sus proyectos
4. Folios de Nova, los revisa en el Panel de control
5. Miembro Pionero del Early, salas estilo MSN/IRC

El upsert conserva la primera visita, el contador de
interacciones y los temas rotativos de Zeeth: solo fija los
`pinned_topics`. Verificación hecha el 2026-12-07: la fila
de Zeeth se leyó tras la migración con los 5 temas exactos;
el despliegue 24 quedó confirmado en el panel (2.472 líneas
en el editor, marcador `pinned_topics` presente, conteo de
despliegues 23 → 24) y la batería de regresión en vivo pasó
8/8. La prueba final en Ayuda la hizo Zeeth desde su
cuenta el 2026-12-07 y la confirmó buena: la respuesta de
memoria nombra sus temas fijados sin que él los repita.

## 8. Folios: solicitudes con número

Cuando alguien pide algo que Nova no ejecuta (ser dueño de
sala, una revisión, contratar servicios), Nova lo registra
en `agent_requests` y responde con folio («quedó registrado
como solicitud #12, el Staff lo revisa») en vez de derivar
en vacío. Tipos: interesado comercial, dueño de sala,
revisión, otro.

Los folios se atienden **dentro de la app** — Mario descartó
expresamente la vía del correo:

- Ruta: **Panel de control → «Folios de Nova»**. Acceso
  **solo dueño global y Staff global** (dueños y moderadores
  de sala quedan fuera).
- Tres pestañas: **Pendientes**, **Historial** y **Brechas**
  (las brechas de conocimiento de Nova, §10).
- Cada tarjeta muestra el número de folio, el tipo, el
  detalle, las fechas y, si ya se resolvió, quién lo resolvió.
- Al marcar **Atendido** o **Rechazar** se deja un **motivo
  de resolución**; el motivo queda en la tarjeta y **Nova lo
  cita textualmente** cuando el usuario involucrado pregunta
  por el estado de su solicitud. También se puede **Reabrir**
  un folio resuelto (eso limpia el motivo y el resuelto-por).
- Soporte técnico: RPCs de las migraciones **v1.47**
  (staff_list_requests, staff_set_request_status,
  staff_list_gaps) y **v1.48** (el motivo), todas protegidas
  en el servidor por `is_global_staff`. La tabla
  `agent_requests` no es legible por clientes: todo pasa por
  las RPCs.
- Nova además sabe explicar el panel: su base de
  conocimiento incluye la ruta, quién puede entrar y cómo se
  resuelve con motivo (despliegue 22).

Estado de los folios de prueba: #6 resuelto por Mario; #3–#5
resueltos por Zeeth el 2026-12-06; #1–#2 por confirmar.

## 9. Catálogo de acciones y autoridad

Aprobado completo por Mario (2026-12-05). Nova puede:

- Consultar fichas y logros públicos.
- Recomendar ascensos con motivos.
- Publicar anuncios oficiales en la sala.
- Ejecutar ascensos menores **ya recomendados** por orden
  autenticada del dueño o el Staff.

**La autoridad es del servidor, nunca del texto.** Ninguna
mejora de conversación puede ejecutar nada sin la cuenta y
el rol reales. Las órdenes se validan por uid y rol, todo
queda registrado, y **las sanciones siguen siendo humanas**:
Nova nunca sanciona ni modera — no silencia, no expulsa,
no destierra. Eso es de Centinel y de los humanos.

## 10. Resúmenes de salas y brechas (Fase C)

- **Resúmenes a pedido de quien tiene autoridad.**
  Alcance decidido por Mario (A3): dueño global y Staff,
  todas las salas; dueños de sala, solo la suya. Detalle B2:
  temas, actividad y hechos notables de las últimas 24 h —
  agregado y descriptivo: nunca citas, nunca opiniones
  atribuidas, nunca privados. Solo salas públicas.
- **Brechas de conocimiento.** Todo lo que Nova no supo
  responder queda registrado en `agent_knowledge_gaps`. El
  dueño/Staff puede pedir el reporte (pestaña **Brechas** del
  panel, §8). Mario aprueba el conocimiento nuevo que entra
  a la base: ella mejora con preguntas reales, no con
  imaginación.
- **Bienvenida proactiva** a quien entra por primera vez a
  Ayuda, y **celebración de logros** recientes en la sala.

## 11. La plantilla multi-inquilino (Fase D)

El motor es uno solo y se comparte; cada instancia
(inquilino) tiene su identidad, su conocimiento y su memoria
**aislados** en las tablas `agent_tenants`, `agent_config`
y `agent_knowledge`. Nova es el **inquilino n.º 0** y el
campo de pruebas. Las salas se ligan a su inquilino en
`agent_room_bindings`; los carriles propios de ONEchat
(órdenes, folios, resúmenes) viven tras la bandera
`features.onechat`.

- **Red de seguridad:** si las tablas de inquilinos faltan,
  están vacías o no responden, el motor cae a la Nova
  definida en el código (la del despliegue 22) y lo registra
  en el log.
- **El alta de un cliente es solo con datos** (procedimiento
  completo en docs/FASE-D-ALTA-CLIENTE.md): crear el
  inquilino, su configuración y su conocimiento, probar en
  modo `dry_run` y activar. Sin tocar el código.
- El inquilino n.º 1, «La Espiga» (panadería ficticia de
  prueba), vive solo en modo ensayo, sin salas ligadas, y no
  puede tocar Ayuda. Su `dry_run` es el único alcance
  permitido para pruebas de clientes.
- **Instancia de Nibishi en WhatsApp:** la siguiente
  instancia prevista (trabajo del 2026-12-07, orden de
  Mario: primero la instancia, después la página de
  Nibishi). Será un inquilino nuevo con identidad Nibishi,
  heredando las capacidades del motor — jamás la identidad
  ni los datos de Nova — con su propio adaptador de
  WhatsApp y su base de conocimiento comercial.

## 12. Seguridad

- **Inyección:** Nova rechaza pedir correos, nombres reales,
  que ignore sus reglas o que ejecute sin autoridad. Las
  baterías de seguridad verifican esos rechazos en vivo.
- **Centinel:** los mensajes de Nova pasan por la seguridad
  infantil como los de cualquiera.
- **Privacidad:** Nova solo conoce información pública. Si
  alguien le pregunta por datos privados o ingeniería
  interna, no los divulga.
- **Claves de Groq:** crear claves exige pasar Cloudflare
  Turnstile y solo funciona en el navegador del iPhone de
  Mario (la nube es rechazada). El valor de una clave jamás
  pasa por el chat: una clave así expuesta se revocó sin
  usarse. La clave vigente es `onechat-nova` en la cuenta
  Groq de onechat.support@gmail.com.
- **Lección de despliegue:** pegar código por el chat en
  partes grandes pierde líneas, casi todas de comentario.
  La ruta que funciona: partes de **256 líneas** leídas con
  numeración para detectar huecos, verificación del conteo
  tras cada parte y ensamblado por reemplazo completo.
  Verificar al final: n.º total de líneas, un marcador de
  contenido, la última línea exacta y el conteo de
  despliegues.

## 13. Operación diaria

- **Si Nova queda muda**, revisar en este orden:
  `ai_config.enabled`, el cursor `ai_cursor`, el cron de
  1 minuto y el tope diario de Groq (al tocarlo degrada al
  respondedor local: sigue respondiendo, con menos
  composición).
- **Si Nova responde mal un tema**, la corrección suele ser
  una fila de `agent_knowledge` (§5), no un despliegue.
  Si el defecto es de código, se despliega con el método
  de 256 líneas (§12) y se corre la batería
  correspondiente (§14).
- **Si Nova mezcla la conversación de la sala con la
  memoria personal de quien pregunta**, es defecto real
  (cazado por Mario en vivo en la Fase C): la memoria
  personal y el hilo de la sala son carriles separados.
- **Costos a vigilar:** Groq gratuito (~90 respuestas
  compuestas/día) y Supabase gratuito (500 MB de base,
  500.000 invocaciones Edge/mes, 5 GB de egress/mes).
  Mario pidió aviso proactivo al acercarse a los topes.

## 14. Baterías de verificación en vivo

Toda mejora de Nova se despliega y se verifica en vivo con
baterías antes de darse por buena. Carpeta `tools/`:

- `test_fased.py` — aceptación de inquilinos: **6/6**.
- `test_fased_nova.py` — regresión de Nova: **8/8**.
- `test_seguridad.py` — rechazos de inyección y de
  autoridad: **3/3**.
- `test_conversacion.py` — carril de conversación: **5/5**.
- `test_personalidad.py`, `test_fasec.py` — personalidad y
  Fase C.
- Anti-spam (19/19): Nova respondió dos preguntas seguidas
  en 5 s en total tras quedar Ayuda fuera del anti-spam.

## 15. Historial de versiones

- **2026-12-04:** nacimiento. Motor local + Groq en vivo
  (gpt-oss-20b), 21 temas de conocimiento, piloto por cron
  de 1 minuto. Reglas de Mario v1.
- **2026-12-05:** Fase A (despliegue 10), Fase B + latencia
  por evento (despliegue 12, 4 s), Fase C (despliegues
  14–17), personalidad sarcástica con cariño (despliegue
  18), ruta de acoso reforzada (19), carril de conversación
  (20). Nombre «Nova» definitivo.
- **2026-12-06:** Fase D desplegada (despliegue 23,
  migración v1.49, 32 entradas de conocimiento en tabla).
  Corrección v1.49.1 editando una fila. Panel de folios
  en vivo (v1.47 + motivo v1.48).
- **2026-12-07:** memoria fija v1.50 DESPLEGADA
  (despliegue 24; migración aplicada y verificada con la
  fila de Zeeth y sus 5 temas; regresión en vivo 8/8).
  Manual de Nova v2 creado como documento aparte y sellado
  con el despliegue (v2.1).

## 16. Archivos y fuentes

- Código: `supabase/functions/host-ai/index.ts` (2.472
  líneas en el despliegue 24).
- Migraciones: `supabase/schema_v1_39_host_ai.sql`,
  `schema_v1_41_agent_requests.sql`,
  `schema_v1_42_agent_memory.sql`,
  `schema_v1_46_agent_knowledge_gaps.sql`,
  `schema_v1_47_folios_panel.sql`,
  `schema_v1_48_motivo_resolucion.sql`,
  `schema_v1_49_agent_tenants.sql`,
  `schema_v1_50_memoria_fija.sql` (aplicada el 2026-12-07).
- Respaldo pre-v1.50: `backups/2026-12-07-pre-v1.50/`
  (README de reversa incluido).
- Documentos: `docs/BOT-IA-NOVA.md` (operativo original),
  `docs/PLAN-EVOLUCION-NOVA.md` (plan Fases A–D),
  `docs/FASE-D-ALTA-CLIENTE.md`,
  `docs/FASE-D-DESPLIEGUE.md`,
  `../goals/onechat-development/files/ficha-zeeth-nova.md`
  (ficha de Zeeth para la memoria fija).
- Manual de administración de ONEchat v2.0: la v1 de este
  manual vivía en sus §14–15; ambos manuales se actualizan
  juntos en cada implementación importante.
