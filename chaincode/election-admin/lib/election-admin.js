'use strict';
const { Contract } = require('fabric-contract-api');
const { requireWriter, txTime } = require('../util');

const key = (id) => `election:${id}`;

class ElectionAdmin extends Contract {
  constructor() { super('ElectionAdmin'); }

  async _load(ctx, id) {
    const b = await ctx.stub.getState(key(id));
    return b && b.length ? JSON.parse(b.toString()) : null;
  }
  async _save(ctx, e) { await ctx.stub.putState(key(e.id), Buffer.from(JSON.stringify(e))); }

  async GetElection(ctx, id) {
    const e = await this._load(ctx, id);
    if (!e) throw new Error(`La elección ${id} no existe`);
    return JSON.stringify(e);
  }

  async StartElection(ctx, id, name, rulesJson) {
    const msp = requireWriter(ctx);
    if (await this._load(ctx, id)) throw new Error(`La elección ${id} ya existe`);
    const rules = JSON.parse(rulesJson);
    const e = { id, name, status: 'OPEN', rules, rulesVersion: 1, startedBy: msp, startedAt: txTime(ctx) };
    await this._save(ctx, e);
    return JSON.stringify(e);
  }

  async CloseElection(ctx, id) {
    const msp = requireWriter(ctx);
    const e = await this._load(ctx, id);
    if (!e) throw new Error(`La elección ${id} no existe`);
    if (e.status !== 'OPEN') throw new Error(`No se puede cerrar: estado ${e.status}`);
    e.status = 'CLOSED'; e.closedBy = msp; e.closedAt = txTime(ctx);
    await this._save(ctx, e);
    return JSON.stringify(e);
  }

  async FinalizeCount(ctx, id, resultsJson) {
    const msp = requireWriter(ctx);
    const e = await this._load(ctx, id);
    if (!e) throw new Error(`La elección ${id} no existe`);
    if (e.status !== 'CLOSED') throw new Error(`Solo se cuenta una elección CLOSED: estado ${e.status}`);
    e.status = 'FINALIZED'; e.results = JSON.parse(resultsJson);
    e.finalizedBy = msp; e.finalizedAt = txTime(ctx);
    await this._save(ctx, e);
    return JSON.stringify(e);
  }

  async UpdateRules(ctx, id, rulesJson) {
    requireWriter(ctx);
    const e = await this._load(ctx, id);
    if (!e) throw new Error(`La elección ${id} no existe`);
    if (e.status === 'FINALIZED') throw new Error('No se pueden modificar reglas de una elección FINALIZED');
    e.rules = JSON.parse(rulesJson); e.rulesVersion += 1; e.rulesUpdatedAt = txTime(ctx);
    await this._save(ctx, e);
    return JSON.stringify(e);
  }
}
module.exports = ElectionAdmin;
