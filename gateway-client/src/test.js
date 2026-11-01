"use strict";
const crypto = require("crypto");
const { connectOrg, submit, evaluate, describeError } = require("./gateway");

const org = process.env.ORG || "org1";
let failed = 0;

async function expect(want, name, fn) {
  try {
    const r = await fn();
    if (want === "pass") console.log(`OK     ${name}`);
    else {
      console.log(`FALLO  ${name} (debía fallar)`);
      failed++;
    }
    return r;
  } catch (e) {
    if (want === "fail")
      console.log(
        `OK     ${name}\n         -> ${describeError(e).slice(0, 260)}`,
      );
    else {
      console.log(`FALLO  ${name}\n         ${describeError(e)}`);
      failed++;
    }
  }
}

async function main() {
  const conn = connectOrg(org);
  console.log(`Conectado a ${conn.target} como ${org}-api (${conn.mspId})\n`);
  const admin = conn.network.getContract("election-admin", "ElectionAdmin");
  const cands = conn.network.getContract("candidates", "Candidates");
  const voting = conn.network.getContract("voting", "Voting");

  const E = `gw${Date.now()}`;
  const h = (s) =>
    crypto.createHash("sha256").update(`${s}-${E}`).digest("hex");

  try {
    await expect(
      "pass",
      "consulta de conectividad (evaluate GetResults)",
      async () => {
        const r = await evaluate(voting, "GetResults", E);
        if (r.total !== 0) throw new Error("se esperaba total 0");
      },
    );

    if (org === "org5") {
      // Auditor: lectura sí, escritura no
      await expect("fail", "Org5 intenta iniciar una elección", () =>
        submit(admin, "StartElection", E, "Org5", "{}"),
      );
      await expect("fail", "Org5 intenta votar", () =>
        submit(voting, "CastVote", E, "c1", h("v1")),
      );
    } else {
      await expect("pass", "iniciar elección (endosan Org1-Org4)", () =>
        submit(
          admin,
          "StartElection",
          E,
          "Elección vía Gateway",
          '{"maxVotes":1}',
        ),
      );
      await expect("pass", "registrar candidato c1 (endosan Org1+Org2)", () =>
        submit(cands, "RegisterCandidate", E, "c1", "Candidata Uno"),
      );
      await expect("pass", "registrar candidato c2", () =>
        submit(cands, "RegisterCandidate", E, "c2", "Candidato Dos"),
      );
      await expect("pass", "voto 1 -> c1", () =>
        submit(voting, "CastVote", E, "c1", h("v1")),
      );
      await expect("pass", "voto 2 -> c1", () =>
        submit(voting, "CastVote", E, "c1", h("v2")),
      );
      await expect("pass", "voto 3 -> c2", () =>
        submit(voting, "CastVote", E, "c2", h("v3")),
      );
      await expect("pass", "recuento: total 3, c1=2, c2=1", async () => {
        const r = await evaluate(voting, "GetResults", E);
        if (r.total !== 3 || r.tally.c1 !== 2 || r.tally.c2 !== 1)
          throw new Error(JSON.stringify(r));
      });
      await expect("fail", "voto duplicado del mismo votante", () =>
        submit(voting, "CastVote", E, "c2", h("v1")),
      );
      await expect("fail", "voto a candidato inexistente", () =>
        submit(voting, "CastVote", E, "zzz", h("v9")),
      );
      await expect("pass", "cerrar elección", () =>
        submit(admin, "CloseElection", E),
      );
      await expect("fail", "votar con la elección cerrada", () =>
        submit(voting, "CastVote", E, "c1", h("v8")),
      );
      await expect("pass", "conteo final", async () => {
        const r = await evaluate(voting, "GetResults", E);
        await submit(admin, "FinalizeCount", E, JSON.stringify(r));
      });
      await expect("pass", "elección FINALIZED y legible", async () => {
        const e = await evaluate(admin, "GetElection", E);
        if (e.status !== "FINALIZED") throw new Error(e.status);
      });
    }
  } finally {
    conn.close();
  }
  console.log(
    failed === 0
      ? `\nGateway (${org}): TODO OK`
      : `\nGateway (${org}): HAY FALLOS`,
  );
  process.exitCode = failed === 0 ? 0 : 1;
}

main().catch((e) => {
  console.error(describeError(e));
  process.exitCode = 1;
});
