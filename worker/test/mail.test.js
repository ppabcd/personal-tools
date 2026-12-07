import { test } from "node:test";
import assert from "node:assert/strict";
import { bytesToLatin1, displayable, displaySender, normalizeAddress, parseMail, topmostAuthenticationResults } from "../src/mail.js";
import { codeInMail } from "../src/code-extractor.js";

const latin1 = (text) => bytesToLatin1(new TextEncoder().encode(text));

test("multipart alternative with quoted-printable and base64 parts", () => {
  const raw = latin1([
    'From: "Dicoding Indonesia" <noreply@dicoding.com>',
    "Subject: =?UTF-8?B?S29kZSB2ZXJpZmlrYXNp?=",
    'Content-Type: multipart/alternative; boundary="b1"',
    "",
    "--b1",
    "Content-Type: text/plain; charset=utf-8",
    "Content-Transfer-Encoding: quoted-printable",
    "",
    "Kode kamu: 482=",
    "913 =E2=80=94 jangan dibagikan",
    "--b1",
    "Content-Type: text/html; charset=utf-8",
    "Content-Transfer-Encoding: base64",
    "",
    btoa("<p>Kode&nbsp;kamu:</p><td><b>482913</b></td>"),
    "--b1--",
  ].join("\r\n"));
  const mail = parseMail(raw);
  assert.equal(mail.subject, "Kode verifikasi");
  assert.equal(displaySender(mail.from), "Dicoding Indonesia");
  assert.equal(mail.plainText.trim(), "Kode kamu: 482913 — jangan dibagikan");
  assert.match(mail.htmlText(), /Kode kamu:\s+482913/);
});

test("folded headers and bare address sender", () => {
  const raw = latin1("From: noreply@github.com\r\nSubject: Your\r\n code\r\n\r\nbody");
  const mail = parseMail(raw);
  assert.equal(mail.subject, "Your code");
  assert.equal(displaySender(mail.from), "noreply@github.com");
});

test("Gmail forwarding envelope senders normalize to the account", () => {
  assert.equal(normalizeAddress("Alex.B+caf_=otp=example.com@gmail.com"), "alexb@gmail.com");
  assert.equal(normalizeAddress("someone+tag@example.com"), "someone+tag@example.com", "tags are Gmail-only");
  assert.equal(normalizeAddress("someone+caf_=otp=relay.example@example.com"), "someone@example.com",
    "Google Workspace forwards carry the same forwarding tag");
  assert.equal(normalizeAddress("some.one+caf_=otp=relay.example@example.com"), "some.one@example.com");
  assert.equal(normalizeAddress("some.one@example.com"), "some.one@example.com");
});

test("HTML is only used when the plain part has no code", () => {
  const raw = latin1([
    "From: Bank <otp@bank.test>",
    "Subject: Verifikasi transaksi",
    'Content-Type: multipart/alternative; boundary="b2"',
    "",
    "--b2",
    "Content-Type: text/plain",
    "",
    "Your email app can't show this message. Open it in a browser.",
    "--b2",
    "Content-Type: text/html",
    "",
    "<p>Kode OTP kamu</p><h1>739 120</h1>",
    "--b2--",
  ].join("\r\n"));
  const mail = parseMail(raw);
  let htmlConversions = 0;
  const counted = { ...mail, htmlText: () => (htmlConversions += 1, mail.htmlText()) };
  assert.equal(codeInMail(counted), "739120");
  assert.equal(htmlConversions, 1);

  const plainOnly = { subject: "Your code", plainText: "Code: 555123", htmlText: () => assert.fail("HTML read") };
  assert.equal(codeInMail(plainOnly), "555123");
});

test("Gmail's link-only forwarding confirmation yields its link", async () => {
  const { gmailConfirmationLink } = await import("../src/code-extractor.js");
  const link = "https://mail-settings.google.com/mail/vf-%5BANGjdJ%5D-abc&amp;x=1";
  const raw = latin1([
    "From: Gmail Team <forwarding-noreply@google.com>",
    "Subject: Gmail Forwarding Confirmation - Receive Mail from alex@gmail.com",
    "Content-Type: text/html",
    "",
    `<p>Click to confirm:</p><a href="${link}">${link}</a>`,
  ].join("\r\n"));
  const mail = parseMail(raw);
  assert.equal(codeInMail(mail), null);
  assert.equal(gmailConfirmationLink(mail), "https://mail-settings.google.com/mail/vf-%5BANGjdJ%5D-abc&x=1");
  assert.equal(gmailConfirmationLink({ plainText: "https://evil.test/mail/x", htmlSource: "" }), null);
});

test("only the topmost authentication result is read, unfolded", () => {
  const raw = "ARC-Authentication-Results: i=2; mx.cloudflare.net;\r\n\tspf=pass smtp.mailfrom=a@x.co\r\n"
    + "Authentication-Results: mx.cloudflare.net; spf=pass smtp.mailfrom=forged@x.co\r\n\r\n"
    + "Authentication-Results: in the body";
  assert.equal(topmostAuthenticationResults(raw), "i=2; mx.cloudflare.net; spf=pass smtp.mailfrom=a@x.co");
  assert.equal(topmostAuthenticationResults("From: a@x.co\r\n\r\nbody"), "");
});

test("addresses that aren't one plain local@domain normalize to nothing", () => {
  assert.equal(normalizeAddress("alex@gmail.com@evil.test"), "");
  assert.equal(normalizeAddress("\"alex@gmail.com\"@evil.test"), "");
  assert.equal(normalizeAddress("@gmail.com"), "");
});

test("display text loses control and bidi-override characters", () => {
  assert.equal(displayable("Your code\u202Egnp.exe\r\nBcc: x"), "Your code gnp.exe  Bcc: x");
});

test("hostile HTML stays fast and doesn't throw", () => {
  const raw = "From: a@x.co\r\nContent-Type: text/html\r\n\r\n"
    + "<style".repeat(8000) + "<".repeat(20000) + "&#99999999; code 123456";
  const started = Date.now();
  const mail = parseMail(raw);
  assert.match(mail.htmlText(), /123456|^\s*$/);
  assert.ok(Date.now() - started < 1000);
  const longFrom = "\"" + "a".repeat(50000);
  assert.equal(typeof displaySender(longFrom), "string");
});
