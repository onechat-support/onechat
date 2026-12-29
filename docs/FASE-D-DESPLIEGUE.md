# Fase D — Paquete de despliegue a producción

**Estado: DESPLEGADO Y VERIFICADO EN PRODUCCIÓN
(2026-12-06, 21:35–22:04 PT).** Despliegue 23 de host-ai.
Baterías en vivo: aceptación 6/6, regresión Nova 8/8 (tras la
corrección de datos v1.49.1), seguridad 3/3, conversación
5/5. Detalle del cierre en `docs/PLAN-EVOLUCION-NOVA.md`.

**Estado original:** construido y verificado EN LOCAL
(2026-12-06). El despliegue lo orquesta la conversación
principal con el método establecido (SQL en el panel +
pegado de la función en partes de 256 líneas con
verificación de conteo). Este documento es la partitura
exacta.

## Qué cambia en producción

1. **Migración** `supabase/schema_v1_49_agent_tenants.sql`:
   tablas `agent_tenants`, `agent_room_bindings`,
   `agent_config`, `agent_knowledge`; `tenant_id` nullable en
   `agent_requests` y `agent_knowledge_gaps`; Nova sembrada
   verbatim como inquilino n.º 0 (32 entradas de conocimiento,
   su prompt y su derivación, byte por byte los del código).
2. **Función** `host-ai` nueva versión (sería el despliegue
   23): `supabase/functions/host-ai/index.ts`, **2.429
   líneas**, MD5 local `7731c2db1b0dd92e78c9d489e8931a85`.
   El motor carga inquilinos por invocación y procesa cada
   sala ligada con su inquilino; si las tablas faltan o están
   vacías, cae a la configuración en código (= Nova del
   despliegue 22): **una migración fallida no puede dejarla
   muda, en ninguna dirección**.

## Pasos (en orden, sin saltarse verificaciones)

### 0. Antes de tocar nada
- [ ] Confirmar que el repo local está en el commit de la
      Fase D (motor + migración + baterías) y que el archivo
      vivo en el editor de Supabase sigue siendo el despliegue
      22 (2.163 líneas en el editor).
- [ ] Anotar el `last_id` actual de `bot_state/ai_cursor`
      (para comparar después: no debe retroceder).

### 1. Aplicar la migración v1.49 (SQL Editor)
- [ ] Pegar y correr `supabase/schema_v1_49_agent_tenants.sql`
      completo. Es idempotente.
- [ ] Verificar la semilla:
  ```sql
  select slug, bot_nickname, enabled from public.agent_tenants;
  -- esperado: 1 fila, slug 'nova'
  select count(*) from public.agent_knowledge k
    join public.agent_tenants t on t.id = k.tenant_id
    where t.slug = 'nova';
  -- esperado: 32
  select room_id from public.agent_room_bindings;
  -- esperado: a755b610-5c1f-4d35-92a5-0f9625962159 (Ayuda)
  select bot_uid from public.agent_tenants where slug = 'nova';
  -- esperado: 843eb0a7-2918-4b2b-b74a-0d3d742d87af
  -- y debe coincidir con bot_state.ai_config.bot_uid
  select value->>'bot_uid' from public.bot_state where key = 'ai_config';
  select system_prompt from public.agent_config;  -- (revisión visual: empieza «Eres Nova, la anfitriona…»)
  ```
- [ ] Con SOLO la migración aplicada (función vieja aún),
      Nova sigue respondiendo en Ayuda (la función del
      despliegue 22 ignora las tablas nuevas): prueba rápida
      de humo con PruebaZeth.

### 2. Semilla del inquilino n.º 1 (prueba de aceptación)
- [ ] Correr `tools/fased_seed_tenant1.sql` (La Espiga, solo
      datos, sin salas ligadas, `dry_run` activo).
- [ ] Verificar: `agent_tenants` tiene 2 filas; La Espiga
      tiene 6 entradas en `agent_knowledge`.

### 3. Desplegar la función (método de 256 líneas)
- [ ] Pegar `supabase/functions/host-ai/index.ts` en partes
      de 256 líneas con conteo por parte y ensamblado por
      reemplazo completo (Ctrl+A + pegar el acumulado), como
      en los despliegues anteriores.
- [ ] Verificación al final del pegado:
  - **Total: 2.429 líneas.**
  - Primera línea: `// ONEchat — host-ai (v1.39 + identidad + acciones + capacidades`
  - Marcadores presentes (buscar en el editor):
    `async function loadTenants`, `async function processRoom`,
    `async function dryRun`, `FASED_HARNESS`,
    `tenant_id: rt.isDefault ? null : rt.id`.
  - Última línea del archivo: `};` del bloque `export { … };`
    (el export cierra con `};` tras `topicOf,`).
- [ ] Deploy y anotar el número de despliegue resultante.

### 4. Baterías, EN ESTE ORDEN
1. **Humo (30 s):** PruebaZeth pregunta en Ayuda «¿cuántas
   salas hay?» → Nova responde como siempre (30 salas).
2. **Aceptación Fase D:** `python3 tools/test_fased.py`
   → esperado **6/6** (La Espiga responde lo suyo por
   dry_run; Nova da 403 al ensayo; aislamiento total).
3. **Regresión de Nova:** `python3 tools/test_fased_nova.py`
   → esperado **8/8** (comportamientos de los despliegues
   14–22 intactos).
4. **Regresiones cortas existentes (opcional pero
   recomendado):** `tools/test_seguridad.py` (3/3) y
   `tools/test_conversacion.py` (5/5).

### 5. Cierre del despliegue
- [ ] Actualizar la cabecera de `docs/PLAN-EVOLUCION-NOVA.md`
      (Fase D DESPLEGADA + n.º de despliegue) y la memoria del
      proyecto; commit local.
- [ ] Vigilar la primera hora: `bot_state/ai_last_run`
      avanzando y respuestas normales en Ayuda.

## Plan de reversa (rollback)

- **Si falla la función nueva:** volver a pegar la versión
  del despliegue 22 (está en git: commit `ea65477`, archivo
  de 2.164 líneas locales) y desplegar. Las tablas de la
  v1.49 pueden quedar: la función vieja las ignora.
- **Si falla la migración a mitad:** la función vieja no la
  necesita; corregir y re-correr (es idempotente). La reversa
  total de la migración está comentada al final del propio
  archivo SQL.
- **Si Nova quedara muda (no debería):** revisar primero
  `ai_config.enabled` y el cursor; el motor nuevo, ante
  cualquier error cargando inquilinos, cae a Nova en código y
  lo deja en el log como `loadTenants:`.
