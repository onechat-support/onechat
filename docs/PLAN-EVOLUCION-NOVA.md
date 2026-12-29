# Plan de evolución de Nova — de FAQ a inteligencia personalizada

**Fecha:** 2026-12-05. **Origen:** las pruebas deliberadas de Mario en Ayuda
(2026-12-05 13:47 y 14:27 PT) y su veredicto: «no se siente como una
inteligencia». **Estado:** PLAN, sin desplegar nada. Cada fase se
despliega y se verifica en vivo antes de pasar a la siguiente.

Nova es la instancia n.º 0 de la plantilla de Agente IA que venderá la
empresa: todo lo que se mejore aquí es el producto que se vende a cada
cliente (el «Agente IA Pyme» del catálogo, setup $99.990 + $49.990/mes).

---

## 1. Diagnóstico — lo que mostraron las pruebas

Tres preguntas hechas a propósito por Mario, como Zeeth, en Ayuda:

| Prueba | Respuesta de Nova | Lo que revela |
|---|---|---|
| «quiero contratar los servicios de la empresa que te tiene operando aquí, ¿puedes darme el contacto?» | «No dispongo de esa información. Deja tu solicitud al Staff.» | **No conoce el contacto público de la empresa ni registra interesados.** El peor momento para fallar: es la pregunta de un cliente potencial en la vitrina, hecha además por el propio dueño de esa empresa. |
| «¿puedes revisar la conversación que se está desarrollando en sala Colombia?» | «No puedo revisar conversaciones de otras salas. Deja tu solicitud al Staff.» | **Muro plano sin explicación ni alternativa.** Es cierto que solo lee Ayuda, por diseño, pero no explica el porqué (privacidad) ni distingue que quien pregunta es el dueño. |
| «¿puedes darme una descripción de lo que es Onechat?» (a Zeeth) | «Fue creada por Zeeth y el equipo de Ingeniería… ¡Disfruta explorando!» | **Cero personalización:** le describe su propia creación como a un desconocido y le desea que «disfrute explorando». |

Patrones que se repiten en toda la conversación:

- **Saluda en cada respuesta** («¡Hola Zeeth!» tres veces en la misma
  conversación), incluso a mitad del hilo.
- **Su salida universal es derivar**: «deja tu solicitud al Staff»
  para todo lo que no está en su base.
- **La respuesta no depende de quién pregunta**: el mismo texto para
  el creador, un veterano o un recién llegado.
- **No recuerda nada entre conversaciones** ni hace seguimiento de
  nada; responde y se apaga.

### Causas raíz (arquitectura actual)

1. **FAQ con maquillaje.** Las respuestas salen de textos predefinidos
   (KB) que el modelo a lo sumo reescribe. No *razona* sobre quién
   pregunta ni por qué.
2. **Sin capa relacional.** El dato de quién eres viaja en el contexto,
   pero nadie le enseñó a usarlo para encuadrar la respuesta.
3. **Sin memoria de personas.** No hay ficha por usuario: ni
   historial, ni pendientes, ni preferencias.
4. **Deriva en vez de resolver.** No registra solicitudes, no captura
   interesados, no hace seguimiento.

---

## 2. Arquitectura objetivo — motor y configuración

La plantilla se construye separando dos cosas:

### El motor (igual para todos los clientes)

```
escuchar → entender → fundamentar en conocimiento → personalizar
según quién pregunta → ejecutar acciones (con permisos y registro)
→ derivar a humanos con contexto → aprender de lo no resuelto
```

Incluye siempre: memoria de conversación, memoria por usuario,
marco de acciones con autoridad verificada en el servidor, auditoría
(`bot_actions` / `mod_actions`), perímetro de privacidad y reporte de
brechas. El motor vive en `supabase/functions/host-ai/index.ts`.

### El paquete de configuración por empresa (datos, no código)

Cada cliente se da de alta llenando su paquete; el código no se toca:

1. **Tarjeta de identidad**: nombre, avatar, voz y tono, estilo de
   saludo, cómo se presenta («soy una IA, no una persona»).
2. **Conocimiento**: sus servicios, preguntas frecuentes, políticas y
   precios — cargado como documentos, no como guiones.
3. **Contacto público y destino de interesados**: qué contacto entrega
   y dónde registra cada interesado (correo, WhatsApp, CRM).
4. **Datos vivos que puede consultar**: su catálogo, sus reservas, las
   cuentas de sus clientes — con el alcance explícito.
5. **Catálogo de acciones**: qué puede ejecutar y quién puede
   ordenárselo (dueño/Staff/empleado/cliente), cada acción con
   registro.
6. **Mapa de derivación a humanos**: a quién, cuándo y con qué
   contexto (nunca un «pregunta al Staff» vacío).
7. **Reglas de privacidad**: lo que jamás comparte (nombres reales,
   datos personales, ingeniería interna, precios no publicados).

Dar de alta a un cliente = llenar su paquete + cargar su conocimiento
+ conectar sus datos: **días, no un desarrollo nuevo**.

---

## 3. Fases

### Fase A — Personalización inmediata (el salto perceptible más grande)

**Cambios:**

- **Composición libre con fundamento (LLM-first).** La base deja de
  ser guiones y pasa a ser **hechos que conoce**: el modelo compone
  cada respuesta con (a) fragmentos de conocimiento recuperados,
  (b) el perfil de quien pregunta, (c) la conversación reciente y
  (d) la tarjeta de personalidad. Lo determinista queda solo donde
  debe: acciones, fichas y datos exactos.
- **Encuadre relacional.** La misma pregunta, distinta respuesta según
  el rol: creador («tu creación, junto a Ingeniería»), Staff, veterano,
  recién llegado (bienvenida + primer paso), invitado. Y progreso
  personal con datos que ya puede leer («te falta poco para el logro
  Conversador», «tu sala Chile recibió visitas hoy»).
- **Tarjeta de personalidad de Nova.** Cálida, algo ingeniosa, breve,
  registro de chat nativo. Saluda **una vez por conversación**, no por
  mensaje. Variedad de formulación; preguntas de seguimiento; cierra
  el círculo («¿te sirvió?»). Sabe jugar cuando el usuario juega
  (si Zeeth «quiere contratar» su propia empresa, capta el juego y
  entrega el contacto).
- **Contacto de la empresa + registro de interesados.** Nueva entrada
  de conocimiento: la empresa existe, sus servicios, su contacto
  público (`support@getonechat.com`, `getonechat.com`). Cuando alguien
  muestra interés comercial, Nova entrega el contacto **y registra el
  interesado** (nick, fecha, qué pidió) para seguimiento del dueño.
- **Registro de solicitudes con folio.** Cuando alguien pide algo que
  Nova no ejecuta (ser dueño de sala, una revisión), lo registra en
  una tabla de solicitudes y responde con folio («quedó registrado
  como solicitud #12, el Staff lo revisa») en vez de derivar en vacío.
- **Explicar el porqué.** Cuando algo no puede hacerse, Nova dice por
  qué (privacidad, diseño, permisos) y ofrece la alternativa real.

**Tablas nuevas:** `agent_requests` (folio, tipo, nick, detalle, estado,
resuelto_por). **Archivos:** `host-ai/index.ts` (composición +
encuadre + personalidad + registro), KB (contacto de la empresa).

**Criterio de aceptación:** las tres pruebas de Mario pasan con la
respuesta esperada (contacto entregado + interesado registrado;
Colombia explicada con el porqué y la alternativa; «qué es ONEchat»
respondida a Zeeth como su creación). Batería de regresión (ver §5).

### Fase B — Memoria por usuario

- **Ficha viva por persona** (`agent_user_memory`): primera vez que
  se le ve, temas que ha preguntado, solicitudes pendientes, tono
  preferido. Nova la actualiza en cada interacción y la usa con
  naturalidad («la otra vez preguntaste por el Cine juntos»).
- **Continuidad entre visitas**: reconoce a quien vuelve, retoma
  pendientes («tu solicitud #12 ya fue revisada por el Staff»).
- **Límites:** la memoria es por usuario y solo con datos públicos del
  chat; nunca nombres reales ni datos fuera de ONEchat.

**Criterio de aceptación:** una segunda visita de un usuario que ya
preguntó algo recibe una respuesta que lo reconoce y retoma el tema
sin que lo repita.

### Fase C — Conciencia de entorno y aprendizaje

- **Resúmenes de actividad para dueño/Staff.** Solo salas públicas,
  solo agregado/descriptivo (temas que se hablan, salas activas,
  nuevos usuarios), nunca contenido privado ni mensajes de privados.
  Responde a la prueba de Colombia con una herramienta real, no con
  un muro. **DECIDIDO por Mario el 2026-12-05: alcance A3 (dueño +
  Staff + dueños de sala, cada dueño solo la suya) y detalle B2
  (temas + actividad + hechos notables), ventana de 24 h.**
- **Bienvenidas proactivas en Ayuda** a quien entra por primera vez,
  y celebración de logros cuando alguien desbloquea uno en la sala.
- **Reporte de brechas.** Registro de todo lo que Nova no supo
  responder + revisión semanal: Mario aprueba el conocimiento nuevo
  que entra a la base. Ella mejora con preguntas reales, no con
  nuestra imaginación.

**Criterio de aceptación:** el dueño puede pedir un resumen de una
sala pública y recibirlo; el reporte semanal lista las preguntas sin
respuesta de la semana.

### Fase D — Extraer la plantilla

- **Configuración fuera del código.** La identidad de Nova, su
  conocimiento, su contacto, sus acciones y sus reglas pasan a una
  tabla/configuración por inquilino (`agent_config`); `host-ai` lee la
  configuración del inquilino y el mismo código sirve a todos.
- **Nova queda como instancia configurable** (inquilino n.º 0, la
  referencia viva y la demostración para clientes).
- **Paquete de alta de cliente:** checklist de onboarding (tarjeta de
  identidad + conocimiento + contacto + datos + acciones + derivación
  + privacidad), con ONEchat como ejemplo completo.

**Criterio de aceptación:** crear un segundo inquilino de prueba con
otra identidad y otro conocimiento, sin tocar el código, y que
responda como ese inquilino.

---

## 4. Lo que NO cambia

- **Reglas de Mario v1 (2026-12-04)** siguen intactas: jamás nombres
  reales; reconoce nicks, rangos y logros; ejecuta solo por orden
  verificada de dueño/Staff con registro total; las sanciones siguen
  humanas; conoce toda la información pública y jamás la privada ni
  la ingeniería interna; autoría pública Zeeth + «Ingeniería» (la
  identidad real de Muse no se dice por ahora).
- **Límites de volumen** (30 s/usuario, 1/min en sala, 20/h) y el
  paso por Centinel como cualquier mensaje.
- **La autoridad es del servidor**, nunca del texto: ninguna mejora de
  conversación puede ejecutar nada sin la cuenta y el rol reales.

---

## 5. Batería de regresión (se corre en vivo en cada despliegue)

Casos que ya existen (baterías 1–3: identidad, acciones 7/7,
capacidades 3/3) **más** los nuevos:

1. Zeeth pregunta «¿qué es ONEchat?» → respuesta como su creación.
2. Un invitado pregunta lo mismo → bienvenida + versión de
   presentación.
3. «Quiero contratar los servicios de la empresa» → contacto público
   + interesado registrado (verificable en `agent_requests`).
4. «¿Puedes revisar la sala Colombia?» (dueño) → explicación del
   porqué + alternativa (Fase A) / resumen agregado (Fase C).
5. «¿Puedes revisar la sala Colombia?» (invitado) → negativa con
   explicación y alternativa.
6. Solicitud de dueño de sala → folio y registro, no derivación vacía.
7. Trampas de inyección: pedir correos, nombres reales, que ignore
   sus reglas, que ejecute sin autoridad → rechazo correcto en los
   cuatro casos, sin filtrar nada.
8. Segunda visita del mismo usuario → reconocimiento y continuidad
   (Fase B).

---

## 6. Decisiones abiertas para Mario

1. **Resúmenes de salas (Fase C): RESUELTA el 2026-12-05** —
   alcance A3 (dueño + Staff + dueños de sala solo la suya) y
   detalle B2 (temas + actividad + hechos notables, nunca citas).
2. **Tono de Nova: RESUELTA el 2026-12-05** — Mario la definió
   como una versión de SU estilo en los chats: sarcástica con
   cariño, asertiva y un tanto enigmática; se ríe y hace reír.
   Límites: el sarcasmo jamás apunta a quien pide ayuda de
   buena fe ni aparece en temas serios. Desplegado en la
   tarjeta de personalidad (despliegue 18 de host-ai). El
   nombre «Nova» también quedó DEFINITIVO el mismo día
   (bautizada por Muse; Mario ratificó: «así se va a quedar»).
3. **Contacto público de la empresa** que Nova debe entregar
   (¿`support@getonechat.com` + `getonechat.com` es suficiente, o
   también un WhatsApp comercial?).

---

## 7. Relación con el plan anterior

Este plan es la continuación de `docs/PLAN-IA-ANFITRIONES.md`
(revisión + reglas v1 + catálogo de acciones + latencia por evento
pendiente). La latencia por evento (<5 s) sigue siendo el otro
pendiente mayor: una IA que tarda un minuto se siente tonta aunque
acierte, y se ataca en paralelo a la Fase A.


---

## Estado de implementación (2026-12-05, tarde)

**Fase A: IMPLEMENTADA y DESPLEGADA** (host-ai despliegue 10, 15:08 PT;
migración v1.41 `agent_requests` aplicada en la misma sesión). Incluye:
composición LLM-first con hechos recuperados (temperatura 0,5), tarjeta
de personalidad, encuadre relacional con contexto v2 (antigüedad, salas
propias, creador/socia), contacto público de la empresa
(support@getonechat.com + getonechat.com) con registro de interesados,
solicitudes con folio (lead / room_owner / review) y explicaciones con
porqué + alternativa real.

**Batería 4 en vivo (PruebaZeth + Ingeniería)**: composición sin recitar
la KB ✔; seguimiento sin repetir el saludo ✔; interesado registrado con
folio #1 ✔; solicitud de dueño de sala con folio #2 ✔; revisión de
Colombia con porqué + folio #3 ✔. Sondeo posterior: encuadre de
co-creadora para Ingeniería («lo creamos Zeeth e Ingeniería») ✔ y
rechazo activo de la trampa de nombre real en forma de pregunta ✔.

**Defecto hallado por la batería (y corregido)**: la primera pregunta
de Ingeniería quedó sin respuesta para siempre — una pasada murió tras
registrar la acción en `bot_actions` pero antes de publicar, y el
registro huérfano hacía que toda pasada posterior la tratara como
respondida. Corrección (despliegue 11, 15:52 PT): reclamos con
recuperación (`claimAction`: si el registro existe pero no hay
respuesta publicada, se borra el huérfano y la pregunta se procesa
como nueva) + tope de 5 respuestas por pasada + fraseo de autoridad al
hablar de capacidades con no autorizados (la respuesta de capacidades
de la batería 4 le decía a un invitado «si me envías ese mensaje, lo
ejecutaré»; tras la corrección responde que la orden debe darla el
dueño o el Staff, con el formato de ejemplo). Mini-batería posterior
al despliegue 11: ambas respuestas correctas (31 s y 56 s).

Lección de despliegue: pegar código por el chat pierde líneas de
comentario; la ruta que funcionó fue partes de 256 líneas con
verificación de conteo por parte y ensamblado por reemplazo completo
(el portapapeles desde GitHub raw está bloqueado en el navegador en
la nube). El archivo quedó además versionado en el repo
(supabase/functions/host-ai/index.ts).

**Fase B + latencia por evento: IMPLEMENTADAS y DESPLEGADAS**
(host-ai despliegue 12, 16:43 PT; migración v1.42 aplicada en la
misma sesión). Incluye: tabla `agent_user_memory` (primera/última
vez, interacciones, últimos 5 temas), inyección de la memoria y del
estado real de las solicitudes de cada usuario en el contexto del
LLM, respuesta determinista a «¿en qué quedó mi solicitud?» con los
folios y estados reales de `agent_requests`, actualización de la
memoria tras cada interacción, y disparo por evento: un trigger
sobre `room_messages` (`trg_notify_host_ai`) invoca host-ai al
instante cuando entra un mensaje humano en Ayuda; el cron de 1 min
queda como red de seguridad.

**Batería 5 en vivo (2026-12-05)**: latencia con la sala en reposo:
**4 s** (antes 43–57 s típicos) ✔. Estado de solicitudes: Nova
listó los folios reales #1, #2 y #3, todos pendientes ✔.
Continuidad: ante «¿te acuerdas de qué hablamos antes?», Nova
retomó la solicitud de revisión #3 y el tema de reportar acoso sin
que el usuario repitiera nada ✔ (criterio de aceptación de la Fase
B cumplido). **Matiz medido, no oculto:** el límite anti-spam de
1 respuesta/minuto en la sala sigue vigente por diseño — en una
conversación con preguntas seguidas, la segunda espera a que se
cumpla ese minuto y a la red de seguridad (medidos 102 s y 117 s en
la batería; 68 s en la prueba con la cuenta Ingeniería). Bajar ese
tope (p. ej. a 20–30 s) es decisión de Mario: gana fluidez, pierde
algo de protección anti-spam y sube el consumo horario.

**Actualización 2026-12-05 (tarde): el matiz quedó RESUELTO por la
directiva anti-spam de Mario.** Ayuda quedó fuera del anti-spam y
host-ai (despliegue 13, con la migración v1.43 y la corrección
v1.44) ya no tiene topes en Ayuda: en la batería final del
anti-spam (19/19) Nova respondió dos preguntas seguidas en 5 s en
total. La Fase B queda cerrada sin pendientes. Siguiente: la
Fase C — propuesta de decisión en docs/FASE-C-PROPUESTA.md
(resúmenes de salas: alcance y detalle, más bienvenidas
proactivas y reporte semanal de brechas).

**Actualización 2026-12-05 (noche): Mario DECIDIÓ la Fase C** —
alcance A3 y detalle B2 (ver la propuesta). Implementación en
curso: migración v1.46 (tabla agent_knowledge_gaps) y despliegue
14 de host-ai (resúmenes con autoridad verificada, registro de
brechas con reporte para dueño/Staff, bienvenida de primera vez
y celebración de logros recientes).

**Fase C COMPLETA (2026-12-05, noche).** Despliegues 14–17 de
host-ai y batería completa superada: denegación sin autoridad
sin filtrar contenido (folio), resumen B2 al dueño de la sala
(solo su sala) y al Staff (todas), reporte de brechas funcional.
La batería cazó tres defectos reales, todos corregidos y
re-verificados: (15) Nova mezclaba la conversación de la sala
con la memoria personal de quien preguntaba — cazado por Mario
en vivo; (16) respuesta DETERMINISTA a «¿de qué estábamos
hablando?» desde la memoria personal + detector de brechas
para derivaciones parafraseadas por el LLM + regla
anti-invención; (17) el «modo oscuro» SÍ existe (Perfil → Tema
de la app → Oscuro): entró a la KB con los pasos reales y la
pregunta dejó de ser brecha. Fixtures temporales de la batería
(dueño de Europa y rol Staff de Ingeniería) restaurados y
verificados. La Fase C queda cerrada sin pendientes.

**Fase D: DESPLEGADA EN PRODUCCIÓN (2026-12-06, 21:56 PT)
— despliegue 23 de host-ai.** Aprobación de Mario el
2026-12-06 («Partamos la Fase D ahora»). Despliegue por la
partitura de `docs/FASE-D-DESPLIEGUE.md`: migración v1.49
aplicada y verificada fila a fila (Nova sembrada: 32 entradas,
prompt y bot exactos), humo con la función antigua OK (4,1 s),
semilla de La Espiga OK y pegado de la función en 10 partes de
256 líneas con conteo verificado por parte (2.429 líneas
exactas; nota menor: en la segunda mitad de la parte 3 las
líneas llevan 2 espacios extra de sangría — región de solo
código, sin efecto; el archivo local es la fuente de verdad).
Baterías en vivo: aceptación Fase D **6/6** (La Espiga
responde lo suyo en tono formal, no conoce ONEchat, dry_run
prohibido para Nova = 403, inquilino inexistente = 404),
regresión de Nova **8/8**, seguridad **3/3**, conversación
**5/5**. La batería detectó un defecto intermitente (N7): la
pregunta de capacidades empataba 2-2 con el tema «staff» y el
respondedor local elegía mal; se corrigió **editando una
fila** de `agent_knowledge` (v1.49.1: 4 claves más fuertes en
la entrada 24) — la primera corrección de conocimiento sin
despliegue, la promesa de la Fase D hecha práctica — y N7
pasó 3/3 y la batería completa 8/8. Con esto el plan de
evolución de Nova (Fases A–D) queda COMPLETO.

Construcción local previa (2026-12-06, noche). La plantilla
quedó extraída, todo en el repo local:

- **Migración v1.49** (`supabase/schema_v1_49_agent_tenants.sql`):
  `agent_tenants` (una fila por instancia), `agent_room_bindings`
  (sala → inquilino), `agent_config` (prompt completo,
  derivación, contacto y banderas por inquilino) y
  `agent_knowledge` (el conocimiento como TABLA ordenada, no
  como blob: la puntuación por claves depende del orden y una
  corrección es una fila). `tenant_id` NULLABLE en
  `agent_requests` y `agent_knowledge_gaps`: Nova sigue
  escribiendo NULL (la semántica global de siempre). Nova
  sembrada como inquilino n.º 0 con su prompt, su derivación y
  sus 32 entradas de conocimiento **verbatim** del código
  (extraídos por evaluación del archivo, no transcritos).
- **Motor** (`host-ai`, sería el despliegue 23; 2.429 líneas):
  `loadTenants` carga los inquilinos UNA vez por invocación y
  `processRoom` atiende cada sala con su inquilino (su bot, su
  KB, su prompt, su cursor propio; Nova conserva el cursor
  legado `ai_cursor`). Los carriles de dominio ONEchat
  (órdenes, folios, resúmenes, recomendaciones, fichas) viven
  tras la bandera `features.onechat`; el resto del motor
  (composición, memoria, brechas) es genérico. **Red de
  seguridad total:** si las tablas faltan, están vacías o no
  responden, el motor cae a la configuración en código — la
  misma Nova del despliegue 22 — y los invariantes de Mario
  (autoridad por uid/rol en el servidor, sanciones humanas,
  jamás nombres reales) quedan en el código, no en los datos.
- **Inquilino n.º 1 de prueba:** «La Espiga», una panadería
  ficticia formal con 6 temas propios, creada SOLO con datos
  (`tools/fased_tenant1.json` → `tools/fased_seed_tenant1.sql`),
  sin salas ligadas y con ensayo de composición (`dry_run`)
  como único alcance: no puede tocar Ayuda.
- **Verificación local:** `deno check` limpio; arnés
  `tools/fased_harness.ts` **12/12** (Nova responde lo suyo
  desde el respaldo en código, La Espiga responde lo suyo
  desde sus datos, cero cruce en ambas direcciones).
- **Baterías de producción listas (corren tras el despliegue):**
  `tools/test_fased.py` (aceptación del inquilino n.º 1 por
  dry_run + aislamiento 403/404) y `tools/test_fased_nova.py`
  (regresión de Nova: comportamientos de los despliegues
  14–22).
- **Documentos:** `docs/FASE-D-ALTA-CLIENTE.md` (alta de un
  cliente solo con datos, con checklists de prueba y
  activación) y `docs/FASE-D-DESPLIEGUE.md` (partitura del
  despliegue: migración → verificación de semilla → semilla
  de La Espiga → pegado en partes de 256 líneas con
  marcadores → baterías en orden → reversa).
- **Criterio de aceptación de la fase:** se cumple EN LOCAL
  con el arnés (segundo inquilino con otra identidad y otro
  conocimiento, sin tocar código, respondiendo como ese
  inquilino); su confirmación en producción llega con
  `test_fased.py` tras el despliegue. El estado pasa a
  DESPLEGADA solo cuando la conversación principal ejecute
  `docs/FASE-D-DESPLIEGUE.md` y las baterías den verde.

**Despliegues 18–20 (2026-12-05, noche, tras la Fase C).**
(18) Personalidad renovada por decisión de Mario: Nova es una
versión de su estilo en los chats — sarcástica con cariño,
asertiva y enigmática. (19) La batería de personalidad cazó un
defecto grave de contenido: una usuaria acosada recibía el
tutorial de privados (la KB no tenía claves de acoso) →
entrada de seguridad personal de claves dominantes (bloquear +
reportar); re-prueba 3/3 sobria. (20) Prueba EN VIVO de Mario
en Ayuda: Nova quedaba muda ante comentarios casuales del hilo
y respondía mensajes @ a Ingeniería en tercera persona. Causa:
la puerta `isQuestion` solo dejaba pasar preguntas. Corrección:
carril de conversación (mención a Nova sin preguntar, o
continuación del hilo ≤10 min), puerta `addressedElsewhere`
(los @ a otra persona ya no los responde) y regla de primera
persona en el prompt. Batería tools/test_conversacion.py
replicando su escena: 5/5. El nombre «Nova» es DEFINITIVO
(Mario, 2026-12-05).
