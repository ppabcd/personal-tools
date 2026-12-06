import { test } from "node:test";
import assert from "node:assert/strict";
import { MAX_SENDERS, isAllowedSender, seededSenderList, validSenderList } from "../src/senders.js";

test("sender lists are cleaned and deduplicated", () => {
  assert.deepEqual(validSenderList([" Alex@Gmail.com", "alex@gmail.com", "work@example.co.id"]),
    ["alex@gmail.com", "work@example.co.id"]);
});

test("bad sender lists are refused", () => {
  assert.equal(validSenderList([]), null);
  assert.equal(validSenderList("alex@gmail.com"), null);
  assert.equal(validSenderList(["not-an-address"]), null);
  assert.equal(validSenderList(["a@b.co,c@d.co"]), null);
  assert.equal(validSenderList([42]), null);
  assert.equal(validSenderList(Array.from({ length: MAX_SENDERS + 1 }, (_, i) => `u${i}@x.co`)), null);
});

test("binding seed splits on commas", () => {
  assert.deepEqual(seededSenderList("a@x.co,b@y.co"), ["a@x.co", "b@y.co"]);
  assert.deepEqual(seededSenderList(undefined), []);
});

test("any listed account may forward, Gmail tags and dots ignored", () => {
  const allowed = ["alex.b@gmail.com", "work@example.co.id"];
  const viaGmail = { envelopeFrom: "alexb+caf_=otp=example.com@gmail.com", headerFrom: "Dicoding <no@dicoding.com>" };
  const viaWork = { envelopeFrom: "work@example.co.id", headerFrom: "GitHub <noreply@github.com>" };
  const stranger = { envelopeFrom: "spam@evil.test", headerFrom: "alex.b@gmail.com" };
  assert.equal(isAllowedSender(viaGmail, allowed), true);
  assert.equal(isAllowedSender(viaWork, allowed), true);
  assert.equal(isAllowedSender(stranger, allowed), false);
});

test("Gmail forwarding confirmation is let through only from Google", () => {
  const header = "Gmail Team <forwarding-noreply@google.com>";
  assert.equal(isAllowedSender({ envelopeFrom: "forwarding-noreply@google.com", headerFrom: header }, []), true);
  assert.equal(isAllowedSender({ envelopeFrom: "x@evil.test", headerFrom: header }, []), false);
  assert.equal(isAllowedSender({ envelopeFrom: "x@evilgoogle.com", headerFrom: header }, []), false);
  assert.equal(isAllowedSender({ envelopeFrom: "bounce@mail.google.com", headerFrom: header }, []), true);
});
