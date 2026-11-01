'use strict';
const { Contract } = require('fabric-contract-api');
const { requireWriter, txTime, collect } = require('../util');

// Llama a otro chaincode del mismo canal y devuelve su respuesta ya parseada
async function call(ctx, cc, args) {
  const res = await ctx.stub.invokeChaincode(cc, args, ctx.stub.getChannelID());
  if (res.status !== 200) throw new Error(`${cc}.${args[0]}: ${res.message || 'error'}`);
  return JSON.parse(res.payload.toString());
}

class Voting extends Contract {
  constructor() { super('Voting'); }

  async CastVote(ctx, electionId, candidateId, voterHash) {
    requireWriter(ctx);
    const election = await call(ctx, 'election-admin', ['ElectionAdmin:GetElection', electionId]);
    if (election.status !== 'OPEN') throw new Error(`La elección no está abierta (estado ${election.status})`);
    await call(ctx, 'candidates', ['Candidates:GetCandidate', electionId, candidateId]);

    // Un voto por votante: la clave incluye el hash del votante, sin contador compartido
    // (un contador sería una "clave caliente" y generaría conflictos MVCC).
    const k = ctx.stub.createCompositeKey('vote', [electionId, voterHash]);
    const cur = await ctx.stub.getState(k);
    if (cur && cur.length) throw new Error('Este votante ya emitió su voto');
    const v = { electionId, candidateId, castAt: txTime(ctx) };
    await ctx.stub.putState(k, Buffer.from(JSON.stringify(v)));
    return JSON.stringify({ ok: true });
  }

  async GetResults(ctx, electionId) {
    const it = await ctx.stub.getStateByPartialCompositeKey('vote', [electionId]);
    const votes = await collect(it);
    const tally = {};
    for (const v of votes) tally[v.candidateId] = (tally[v.candidateId] || 0) + 1;
    return JSON.stringify({ electionId, total: votes.length, tally });
  }
}
module.exports = Voting;
