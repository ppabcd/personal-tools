import { test } from "node:test";
import assert from "node:assert/strict";
import { extractCode } from "../src/code-extractor.js";

test("code in the subject", () => {
  assert.equal(extractCode("482913 is your Instagram code", "Someone tried to log in."), "482913");
});

test("Indonesian bank style", () => {
  const body = "Kode OTP Anda adalah 482913. Jangan berikan kode ini kepada siapa pun.";
  assert.equal(extractCode("Kode Verifikasi", body), "482913");
});

test("code on the line after the label", () => {
  const body = "Hi Alex,\nYour verification code is:\n\n591 044\n\nIt expires in 10 minutes.";
  assert.equal(extractCode("Sign in to Dicoding", body), "591044");
});

test("eight digit device code", () => {
  assert.equal(extractCode("[GitHub] Please verify your device", "Verification code: 12345678"), "12345678");
});

test("alphanumeric code", () => {
  assert.equal(extractCode("Your login code", "Use this code to sign in: K7Q2ZP"), "K7Q2ZP");
});

test("Gmail forwarding confirmation (9 digits)", () => {
  const body = "Confirmation code: 857120394\n\nTo allow alex@gmail.com to automatically forward mail...";
  assert.equal(extractCode("(#857120394) Gmail Forwarding Confirmation", body), "857120394");
});

test("order emails yield nothing", () => {
  const body = "Pesanan #123456 sudah dibayar.\nTotal Rp 150.000\nTanggal 06/12/2026";
  assert.equal(extractCode("Pembayaran berhasil", body), null);
});

test("years and prices near a keyword lose to the real code", () => {
  const body = "Copyright 2026\nYour security code is 318822\nPrice: $1999";
  assert.equal(extractCode("Security code", body), "318822");
});

test("plain newsletter yields nothing", () => {
  assert.equal(extractCode("Weekly digest", "Here are 12 new articles for you.\nUnsubscribe"), null);
});
