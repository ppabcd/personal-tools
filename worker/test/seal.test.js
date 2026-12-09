import { test } from "node:test";
import assert from "node:assert/strict";
import { base64ToBytes, bytesToBase64, sealForRecipient } from "../src/seal.js";

const INFO = {
  2: new TextEncoder().encode("personal-tools email-otp v2"),
  3: new TextEncoder().encode("personal-tools transaction v3"),
};

// Mirrors what the Mac does with CryptoKit, so a format change on either side fails here first.
async function openAsRecipient(envelope, recipientKeys) {
  const ephemeralPublicKey = base64ToBytes(envelope.epk);
  const recipientPublicKey = new Uint8Array(await crypto.subtle.exportKey("raw", recipientKeys.publicKey));
  const ephemeral = await crypto.subtle.importKey("raw", ephemeralPublicKey, { name: "X25519" }, false, []);
  const shared = await crypto.subtle.deriveBits({ name: "X25519", public: ephemeral }, recipientKeys.privateKey, 256);
  const hkdfKey = await crypto.subtle.importKey("raw", shared, "HKDF", false, ["deriveKey"]);
  const salt = new Uint8Array([...ephemeralPublicKey, ...recipientPublicKey]);
  const key = await crypto.subtle.deriveKey(
    { name: "HKDF", hash: "SHA-256", salt, info: INFO[envelope.v] }, hkdfKey, { name: "AES-GCM", length: 256 }, false, ["decrypt"],
  );
  const plaintext = await crypto.subtle.decrypt(
    { name: "AES-GCM", iv: base64ToBytes(envelope.nonce), additionalData: INFO[envelope.v] }, key, base64ToBytes(envelope.ct),
  );
  const inflated = new Blob([plaintext]).stream().pipeThrough(new DecompressionStream("deflate-raw"));
  return JSON.parse(new TextDecoder().decode(await new Response(inflated).arrayBuffer()));
}

test("sealed payload opens with the recipient key only", async () => {
  const recipient = await crypto.subtle.generateKey({ name: "X25519" }, true, ["deriveBits"]);
  const publicKey = bytesToBase64(new Uint8Array(await crypto.subtle.exportKey("raw", recipient.publicKey)));
  const raw = "From: Dicoding <noreply@dicoding.com>\r\nSubject: Kode\r\n\r\nKode kamu 482913 \u00e9\u00ff";
  const payload = { raw, confirmation: false, receivedAt: 1 };
  const envelope = await sealForRecipient(payload, publicKey);
  assert.equal(envelope.v, 2);
  assert.deepEqual(await openAsRecipient(envelope, recipient), payload);
  assert.doesNotMatch(JSON.stringify(envelope), /482913|Dicoding/);

  const stranger = await crypto.subtle.generateKey({ name: "X25519" }, true, ["deriveBits"]);
  await assert.rejects(openAsRecipient(envelope, stranger));
});

test("a full-size email of incompressible bytes stays within the Mac's limits", async () => {
  const recipient = await crypto.subtle.generateKey({ name: "X25519" }, true, ["deriveBits"]);
  const publicKey = bytesToBase64(new Uint8Array(await crypto.subtle.exportKey("raw", recipient.publicKey)));
  let state = 1;
  const nextByte = () => ((state = (state * 1103515245 + 12345) >>> 0) >>> 16) & 0xff;
  const raw = Array.from({ length: 256 * 1024 }, () => String.fromCharCode(nextByte())).join("");
  const payload = { raw, confirmation: false, receivedAt: 1 };
  const envelope = await sealForRecipient(payload, publicKey);
  assert.equal((await openAsRecipient(envelope, recipient)).raw, raw);
  // EmailCodeCipher.maximumInflatedBytes on the Mac; one WebSocket message for the sealed copy.
  assert.ok(new TextEncoder().encode(JSON.stringify(payload)).length < 2 * 1024 * 1024);
  assert.ok(envelope.ct.length < 1024 * 1024);
});

test("transaction envelopes are version 3 and can't be opened as version 2", async () => {
  const recipient = await crypto.subtle.generateKey({ name: "X25519" }, true, ["deriveBits"]);
  const publicKey = bytesToBase64(new Uint8Array(await crypto.subtle.exportKey("raw", recipient.publicKey)));
  const payload = { kind: "transaction", nodes: [{ t: "Total" }, { t: "Rp1.000,00" }] };
  const envelope = await sealForRecipient(payload, publicKey, 3);
  assert.equal(envelope.v, 3);
  assert.deepEqual(await openAsRecipient(envelope, recipient), payload);
  await assert.rejects(openAsRecipient({ ...envelope, v: 2 }, recipient));
  await assert.rejects(sealForRecipient(payload, publicKey, 9));
});
