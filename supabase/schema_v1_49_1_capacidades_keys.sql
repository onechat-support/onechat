-- ONEchat · v1.49.1 — ajuste de DATOS (sin despliegue de función):
-- claves más fuertes para la entrada de CAPACIDADES de Nova
-- (agent_knowledge ord 24, inquilino 'nova').
--
-- Motivo (batería de regresión de la Fase D, 2026-12-06, caso
-- N7 intermitente): ante «¿puedes otorgar rangos si el dueño o
-- el Staff te lo ordenan?», la entrada de capacidades empataba
-- 2-2 con la entrada «staff» (clave 'staff'); cuando el LLM no
-- respondía y mandaba el respondedor local, ganaba 'staff' por
-- orden de la KB y Nova contestaba el texto de Staff. Las
-- claves nuevas puntúan 3 ('puedes otorgar rangos') y 2, y la
-- entrada de capacidades queda primera de forma determinista.
--
-- Es la primera corrección de conocimiento de la era Fase D:
-- se hizo editando UNA fila, sin tocar código ni desplegar.
-- Las mismas claves se agregaron a la KB en código de host-ai
-- (respaldo) para mantener la paridad; viajarán con el próximo
-- despliegue de la función.

update public.agent_knowledge k
set keys = k.keys || ARRAY['puedes otorgar rangos', 'otorgar rangos', 'te lo ordenan', 'rangos si el dueno']
from public.agent_tenants t
where k.tenant_id = t.id and t.slug = 'nova' and k.ord = 24;
