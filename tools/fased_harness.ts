// ONEchat · Fase D — arnés LOCAL de aceptación (sin desplegar).
//
// Prueba que el motor de host-ai compone como DOS inquilinos
// distintos desde DATOS, sin tocar el código entre uno y otro:
//   · Nova (inquilino n.º 0) desde las constantes en código
//     (el respaldo verbatim de la v1.49), y
//   · «La Espiga» (inquilino n.º 1) desde su paquete de
//     configuración (tools/fased_tenant1.json, la misma fuente
//     de la semilla SQL tools/fased_seed_tenant1.sql).
// Y que ninguno cruza conocimiento ni identidad con el otro.
//
// Uso:  FASED_HARNESS=1 deno run --allow-env --allow-read \
//         tools/fased_harness.ts
// (FASED_HARNESS=1 impide que index.ts registre Deno.serve al
// importarlo; en producción esa variable no existe.)
//
// Solo ejercita la composición pura (scoreKB / retrieveFacts /
// localAnswer / topicOf): no llama al LLM ni a la base.

import {
  ESCALATION,
  KB,
  SYSTEM_PROMPT,
  localAnswer,
  retrieveFacts,
  scoreKB,
  topicOf,
} from "../supabase/functions/host-ai/index.ts";

type KBEntry = { keys: string[]; answer: string };

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./fased_tenant1.json", import.meta.url)),
) as {
  slug: string;
  system_prompt: string;
  escalation_text: string;
  knowledge: KBEntry[];
};
const ESPIGA_KB = fixture.knowledge;
const ESPIGA_PROMPT = fixture.system_prompt;

let failures = 0;
function check(name: string, cond: boolean, detail = "") {
  console.log(`${cond ? "✔" : "✘ FALLO"} ${name}${detail ? ` — ${detail}` : ""}`);
  if (!cond) failures++;
}

// ---------- Nova (inquilino n.º 0, respaldo en código) ----------
const novaSalas = localAnswer(KB, "¿cuántas salas hay en ONEchat?");
check("Nova: KB de salas", !!novaSalas && novaSalas.includes("30 salas"));

const acoso = scoreKB(KB, "hay un usuario que me acosa por mensajes privados, ¿qué hago?");
check(
  "Nova: la entrada de seguridad gana la recuperación",
  acoso.length > 0 && acoso[0].answer.includes("Bloquéalo"),
);
const novaNick = retrieveFacts(KB, "¿cómo puedo cambiar mi nick?");
check("Nova: hechos de cambio de nick", !!novaNick && novaNick.includes("Perfil"));
check(
  "Nova: su prompt es SU tarjeta (sarcástica, primera persona)",
  SYSTEM_PROMPT.includes("Nova") && SYSTEM_PROMPT.includes("SARCÁSTICA"),
);
check(
  "Nova: su derivación es la de Ayuda/Staff",
  ESCALATION.includes("Staff"),
);

// ---------- La Espiga (inquilino n.º 1, solo datos) ----------
const espHorario = localAnswer(ESPIGA_KB, "¿a qué hora abren?");
check(
  "Espiga: responde SU horario",
  !!espHorario && espHorario.includes("8:00"),
);
const espEnvios = localAnswer(ESPIGA_KB, "¿hacen envíos a domicilio?");
check(
  "Espiga: responde SUS envíos",
  !!espEnvios && espEnvios.includes("$2.500"),
);
check(
  "Espiga: su prompt es formal y de la panadería (sin Nova)",
  ESPIGA_PROMPT.includes("La Espiga") && ESPIGA_PROMPT.includes("FORMAL") &&
    !ESPIGA_PROMPT.includes("Nova"),
);
check(
  "Espiga: su tema se clasifica con SUS claves",
  topicOf(ESPIGA_KB, "¿a qué hora cierran?") === "a que hora cierran",
);

// ---------- Aislamiento cruzado ----------
check(
  "Espiga NO sabe de ONEchat (sin hechos → derivación suya)",
  localAnswer(ESPIGA_KB, "¿cuántas salas hay en ONEchat?") === null &&
    retrieveFacts(ESPIGA_KB, "¿qué es ONEchat?") === null,
);
const novaPanaderia = retrieveFacts(KB, "¿hacen envíos a domicilio de tortas?");
check(
  "Nova NO sabe de la panadería",
  novaPanaderia === null || !novaPanaderia.includes("La Espiga"),
);
check(
  "Espiga NO conoce el panel de folios ni las salas",
  retrieveFacts(ESPIGA_KB, "¿dónde está el panel de folios?") === null &&
    localAnswer(ESPIGA_KB, "¿cómo creo una sala?") === null,
);

console.log(failures === 0
  ? "\nARNÉS FASE D: TODO ✔ (dos inquilinos, cero cruce)"
  : `\nARNÉS FASE D: ${failures} FALLO(S)`);
Deno.exit(failures === 0 ? 0 : 1);
