"use strict";
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const grpc = require("@grpc/grpc-js");
const { connect, hash, signers } = require("@hyperledger/fabric-gateway");

const BUILD = process.env.BUILD_DIR || path.resolve(__dirname, "../../build");
const DOMAIN = process.env.DOMAIN || "localho.st";
const PORT = process.env.HTTPS_PORT || "443";
const CHANNEL = process.env.CHANNEL_NAME || "votium-channel";

const read = (p) => fs.readFileSync(p);

function onlyFile(dir) {
  const files = fs.readdirSync(dir).filter((n) => !n.startsWith("."));
  if (files.length !== 1)
    throw new Error(`Se esperaba 1 archivo en ${dir} y hay ${files.length}`);
  return path.join(dir, files[0]);
}

// org: 'org1'..'org5'
function connectOrg(org, { peer = "peer1", user = `${org}-api` } = {}) {
  const mspId = `Org${org.replace("org", "")}MSP`;
  const userMsp = path.join(BUILD, "enrollments", org, "users", user, "msp");
  const tlsRoot = read(
    path.join(
      BUILD,
      "channel-msp",
      "peerOrganizations",
      org,
      "msp",
      "tlscacerts",
      "tlsca-signcert.pem",
    ),
  );
  const tlsCert = read(path.join(BUILD, "tls-clients", org, "tls.crt"));
  const tlsKey = read(path.join(BUILD, "tls-clients", org, "tls.key"));

  const target = `${org}-${peer}.${DOMAIN}:${PORT}`;
  const client = new grpc.Client(
    target,
    grpc.credentials.createSsl(tlsRoot, tlsKey, tlsCert),
  );

  const identity = {
    mspId,
    credentials: read(path.join(userMsp, "signcerts", "cert.pem")),
  };
  const signer = signers.newPrivateKeySigner(
    crypto.createPrivateKey(read(onlyFile(path.join(userMsp, "keystore")))),
  );

  const gateway = connect({
    client,
    identity,
    signer,
    hash: hash.sha256,
    evaluateOptions: () => ({ deadline: Date.now() + 10000 }),
    endorseOptions: () => ({ deadline: Date.now() + 30000 }),
    submitOptions: () => ({ deadline: Date.now() + 15000 }),
    commitStatusOptions: () => ({ deadline: Date.now() + 60000 }),
  });
  return {
    mspId,
    target,
    network: gateway.getNetwork(CHANNEL),
    close() {
      gateway.close();
      client.close();
    },
  };
}

const dec = new TextDecoder();
const parse = (bytes) => {
  const s = dec.decode(bytes);
  return s ? JSON.parse(s) : null;
};
const submit = async (contract, fn, ...args) =>
  parse(await contract.submitTransaction(fn, ...args));
const evaluate = async (contract, fn, ...args) =>
  parse(await contract.evaluateTransaction(fn, ...args));

function describeError(err) {
  const parts = [`${err.constructor.name}: ${err.message}`];
  if (err.code !== undefined) parts.push(`code=${err.code}`);
  if (Array.isArray(err.details) && err.details.length) {
    parts.push(
      "| " +
        err.details
          .map((d) => `${d.mspId || ""} ${d.address || ""}: ${d.message}`)
          .join(" | "),
    );
  }
  return parts.join(" ");
}

module.exports = { connectOrg, submit, evaluate, describeError };
