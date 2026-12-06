# Folios de Nova visibles para el dueño — correo oficial

**DECISIÓN DE MARIO (2026-12-06): NO correo — panel dentro de la
app.** Pidió que el Staff pueda verlos y resolverlos ahí, que
Nova consulte el estado cuando el usuario involucrado pregunte,
y acceso SOLO para el dueño y el Staff global. **HECHO Y EN VIVO
el 2026-12-06**: migración v1.47 (RPCs staff_*), página «Folios
de Nova» en el Panel de control (app web v2026.12.06.1), Nova
despliegue 21 informa estado con resolved_by y fecha; circuito
verificado de punta a punta. Este diseño de correo queda como
antecedente descartado.

**Idea de Mario (2026-12-06):** los folios que genera Nova
(agent_requests: leads, dueños de sala, revisiones) hoy solo
viven en la base de datos; él no los ve en ningún lugar.
Propuesta suya: enviarlos al correo oficial del chat
(support@getonechat.com) en formato profesional.

## Diseño (preparado, pendiente de su aprobación)

- **Disparo:** cada folio NUEVO genera un correo (son pocos:
  5 en el primer día completo de Nova). El correo lleva el
  folio completo y, al pie, la lista de los demás folios que
  siguen pendientes — así cada correo muestra el panorama
  entero, no solo el nuevo.
- **Remitente:** `ONEchat <support@getonechat.com>` — la misma
  identidad ya autenticada en Brevo para los correos de
  Supabase. **Destino:** support@getonechat.com (el buzón Zoho
  que Mario ya lee).
- **Envío:** API transaccional de Brevo desde una función
  nueva `notify-folio` (o desde host-ai al crear el folio),
  con la clave de Brevo como secreto de Supabase.
- **Registro:** migración v1.47 — columna `notified_at` en
  agent_requests; el folio se marca al enviarse (sin duplicar
  correos si la función reintenta).
- **Contenido del correo** (asunto):
  `ONEchat · Folio #6 — Revisión solicitada por Mkrena`
  Cuerpo: tabla con Folio / Tipo / Usuario / Fecha / Detalle
  textual, y sección «También pendientes»: #1 lead, #3
  revisión… con su antigüedad. Pie: «Generado por Nova,
  anfitriona de Ayuda · getonechat.com».

## Lo único que falta de Mario

Crear una **clave API en Brevo** (2 minutos, desde su cuenta)
y cargarla como secreto en Supabase — el mismo procedimiento
guiado que hicimos con la clave de Groq: la clave no pasa por
el chat; se crea en Brevo y se pega directo en Supabase.

## Alternativa considerada

Panel Staff dentro de la app con la lista de folios: es el
hogar «definitivo», pero exige pantalla nueva + republicar la
app, y Mario no vive dentro de un panel — vive en su correo.
El correo gana como primer paso; el panel puede venir con la
Fase D (plantilla del Agente IA Pyme, que igual necesitará
una bandeja de folios para los clientes).
