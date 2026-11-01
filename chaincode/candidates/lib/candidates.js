'use strict';
const { Contract } = require('fabric-contract-api');
const { requireWriter, txTime, collect } = require('../util');

class Candidates extends Contract {
  constructor() { super('Candidates'); }

  _key(ctx, electionId, candidateId) {
    return ctx.stub.createCompositeKey('candidate', [electionId, candidateId]);
  }

  async RegisterCandidate(ctx, electionId, candidateId, name) {
    const msp = requireWriter(ctx);
    const k = this._key(ctx, electionId, candidateId);
    const cur = await ctx.stub.getState(k);
    if (cur && cur.length) throw new Error(`El candidato ${candidateId} ya está registrado`);
    const c = { electionId, candidateId, name, registeredBy: msp, registeredAt: txTime(ctx) };
    await ctx.stub.putState(k, Buffer.from(JSON.stringify(c)));
    return JSON.stringify(c);
  }

  async GetCandidate(ctx, electionId, candidateId) {
    const b = await ctx.stub.getState(this._key(ctx, electionId, candidateId));
    if (!b || !b.length) throw new Error(`El candidato ${candidateId} no existe`);
    return b.toString();
  }

  async ListCandidates(ctx, electionId) {
    const it = await ctx.stub.getStateByPartialCompositeKey('candidate', [electionId]);
    return JSON.stringify(await collect(it));
  }
}
module.exports = Candidates;
