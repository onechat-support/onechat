# Fase C de Nova — Propuesta para decisión de Mario (2026-12-05)

Fases A y B están completas y verificadas en vivo. La Fase C es
«Conciencia de entorno y aprendizaje» (docs/PLAN-EVOLUCION-NOVA.md).
Tiene tres piezas; solo la primera necesita una decisión de Mario.
Las otras dos van incluidas tal cual se describen abajo.

## 1. Resúmenes de actividad de salas — DECIDIDO (Mario, 2026-12-05)

**Decisión A: A3** — dueño + Staff + dueños de sala (cada dueño
solo su sala). **Decisión B: B2** — temas + actividad + hechos
notables. Ventana del resumen: últimas 24 horas.

Nova responde en Ayuda a «¿qué está pasando en la sala X?» con un
resumen **agregado y descriptivo**: temas que se hablan, salas
activas, usuarios nuevos. Solo salas públicas. **Nunca** contenido
privado, nunca citas textuales de mensajes de otros usuarios, nunca
privados. Esto responde por fin a la prueba de Colombia con una
herramienta real, no con un muro.

### Decisión A — ¿Quién puede pedirlos?

- **A1. Solo el dueño (Zeeth).** Lo más conservador. El Staff
  seguiría pidiendo los resúmenes al dueño.
- **A2. Dueño + Staff (recomendado).** El Staff necesita la misma
  conciencia de situación para moderar; el resumen es agregado,
  no expone contenido privado. La orden se verifica por rol real,
  como el catálogo v1.
- **A3. Dueño + Staff + dueños de sala (solo su sala).** Cada
  dueño de sala puede pedir el resumen de su propia sala.

### Decisión B — Nivel de detalle

- **B1. Temas y actividad.** Ejemplo: «Colombia hoy: 40 mensajes,
  temas principales: música y fútbol; 3 usuarios nuevos.»
- **B2. Temas + actividad + hechos notables (recomendado).**
  Ejemplo: «Colombia hoy: 40 mensajes, temas: música y fútbol;
  3 usuarios nuevos; 2 logros desbloqueados; 1 reporte resuelto.»
- **Nunca:** citas de mensajes, ni nombres asociados a opiniones,
  ni nada de privados.

### Cómo se verifica la autoridad

Igual que el catálogo v1: Nova lee el `global_role` real de quien
pregunta y el rol de sala; un invitado o un miembro que pregunte
por otra sala recibe la negativa con el porqué y la alternativa
(«deja la solicitud y el Staff la revisa», con folio).

## 2. Bienvenidas proactivas y celebraciones (sin decisión)

- Nova saluda en Ayuda a quien entra por primera vez (una sola
  vez, con el primer paso concreto: registrarse, visitar la
  General, ver sus logros).
- Cuando alguien desbloquea un logro estando en Ayuda, Nova lo
  celebra en la sala (sin revelar nada privado).

## 3. Reporte de brechas (sin decisión)

- Nova registra todo lo que no supo responder (tabla nueva
  `agent_knowledge_gaps`: pregunta, tema, fecha).
- Cada semana entrega el listado; Mario aprueba qué conocimiento
  nuevo entra a la base. Ella mejora con preguntas reales, no con
  nuestra imaginación.

## Criterio de aceptación

- El dueño (y el Staff, según la decisión) pide el resumen de una
  sala pública y lo recibe; un invitado que lo pide recibe la
  negativa correcta.
- El reporte semanal lista las preguntas sin respuesta de la semana.
- Batería de regresión ampliada: las 8 pruebas del plan + 2 nuevas
  (resumen con autoridad correcta / resumen denegado sin filtrar).

## Trabajo estimado

- Una migración (la siguiente numeración libre al ejecutarla; la
  v1.45 está reservada para la liberación de Cine juntos) con la
  tabla de brechas y la detección determinista de pedidos de
  resumen.
- Un despliegue de host-ai (el 14) con la composición de
  resúmenes desde datos agregados en vivo.
- Batería en vivo con PruebaZeth + Ingeniería.
