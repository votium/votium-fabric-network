'use strict';
// Solo Org1-Org4 pueden escribir. Org5 (auditor) es de solo lectura.
const WRITERS = ['Org1MSP', 'Org2MSP', 'Org3MSP', 'Org4MSP'];
exports.requireWriter = (ctx) => {
  const msp = ctx.clientIdentity.getMSPID();
  if (!WRITERS.includes(msp)) throw new Error(`El MSP ${msp} no tiene permiso de escritura`);
  return msp;
};
// Timestamp determinista de la transacción (nunca Date.now() en chaincode)
exports.txTime = (ctx) => {
  const t = ctx.stub.getTxTimestamp();
  return new Date(Number(t.seconds.toString()) * 1000).toISOString();
};
exports.collect = async (iter) => {
  const out = [];
  for (let r = await iter.next(); !r.done; r = await iter.next()) {
    out.push(JSON.parse(r.value.value.toString()));
  }
  await iter.close();
  return out;
};
