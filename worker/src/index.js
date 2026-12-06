// Personal Tools OTP relay, deployed into the owner's own Cloudflare account by the app.
//   email(): forwarded OTP email -> code extracted -> sealed for the Mac -> kept ≤10 min -> pushed.
//   fetch(): the Mac's authenticated WebSocket (/v1/stream), catch-up list (/v1/codes) and
//            allowed-sender list (/v1/senders, GET or PUT).
// The email itself is never stored or logged; only the sealed result is.

import { DurableObject } from "cloudflare:workers";
import { bytesToLatin1, displayable, displaySender, parseMail, topmostAuthenticationResults } from "./mail.js";
import { isGmailForwardingConfirmation, senderRejection, seededSenderList, validSenderList } from "./senders.js";
import { codeInMail, gmailConfirmationLink } from "./code-extractor.js";
import { sealForRecipient } from "./seal.js";

// OTP emails are a few KB and the code sits near the top; reading less keeps CPU per email low.
const MAX_RAW_BYTES = 64 * 1024;
const MAX_SUBJECT_LENGTH = 200;
const CODE_LIFETIME_MS = 10 * 60 * 1000;
// Pending codes kept at once; beyond this the oldest go, so a flood can't pile up on the Mac.
const MAX_PENDING_CODES = 50;

export default {
  async email(message, env) {
    const allowedSenders = await (await inbox(env).fetch("https://inbox/senders")).json();
    const raw = await readRaw(message.raw);
    const senders = {
      envelopeFrom: message.from,
      headerFrom: message.headers.get("from") ?? "",
      authenticationResults: topmostAuthenticationResults(raw),
    };
    const rejection = senderRejection(senders, allowedSenders);
    if (rejection) {
      // Seen only in the owner's own Worker logs; the result header holds addresses and IPs, no mail content.
      if (rejection.includes("authentication")) console.log(rejection, senders.authenticationResults);
      message.setReject(rejection);
      return;
    }
    const mail = parseMail(raw);
    const receivedAt = Date.now();
    const envelope = await sealForRecipient(
      {
        sender: displayable(displaySender(mail.from)),
        subject: displayable(mail.subject).slice(0, MAX_SUBJECT_LENGTH),
        code: codeInMail(mail),
        link: isGmailForwardingConfirmation(senders) ? gmailConfirmationLink(mail) : null,
        receivedAt,
      },
      env.RECIPIENT_PUBLIC_KEY,
    );
    const delivery = { id: crypto.randomUUID(), receivedAt, expiresAt: receivedAt + CODE_LIFETIME_MS, envelope };
    await inbox(env).fetch("https://inbox/deliver", { method: "POST", body: JSON.stringify(delivery) });
  },

  async fetch(request, env) {
    if (!(await isAuthorized(request, env))) return new Response("Unauthorized", { status: 401 });
    const { pathname } = new URL(request.url);
    if (pathname === "/v1/stream") return inbox(env).fetch(new Request("https://inbox/stream", request));
    if (pathname === "/v1/codes") return inbox(env).fetch("https://inbox/codes");
    if (pathname === "/v1/senders") return inbox(env).fetch(new Request("https://inbox/senders", request));
    return new Response("Not found", { status: 404 });
  },
};

// One inbox per deployment: each owner runs their own Worker.
export class OtpInbox extends DurableObject {
  async fetch(request) {
    const { pathname } = new URL(request.url);
    if (pathname === "/stream") return this.openStream();
    if (pathname === "/codes") return Response.json(await this.pendingCodes());
    if (pathname === "/deliver") return this.deliver(await request.json());
    if (pathname === "/senders" && request.method === "PUT") return this.replaceSenders(await request.json());
    if (pathname === "/senders") return Response.json(await this.allowedSenders());
    return new Response("Not found", { status: 404 });
  }

  // A new deploy carries the list the owner just entered: it replaces whatever an older deploy
  // stored. Edits made through PUT /v1/senders then last until the next deploy.
  async allowedSenders() {
    const seed = seededSenderList(this.env.ALLOWED_SENDERS);
    const seedText = seed.join(",");
    if ((await this.ctx.storage.get("seededFrom")) !== seedText) {
      await this.ctx.storage.put({ allowedSenders: seed, seededFrom: seedText });
      return seed;
    }
    return (await this.ctx.storage.get("allowedSenders")) ?? seed;
  }

  async replaceSenders(value) {
    const senders = validSenderList(value);
    if (!senders) return new Response("Expected 1–20 email addresses", { status: 400 });
    await this.ctx.storage.put("allowedSenders", senders);
    return Response.json(senders);
  }

  async openStream() {
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server);
    for (const code of await this.pendingCodes()) server.send(JSON.stringify(code));
    return new Response(null, { status: 101, webSocket: client });
  }

  async deliver(code) {
    await this.ctx.storage.put(`code:${code.id}`, code);
    await this.dropOldestBeyondLimit();
    if ((await this.ctx.storage.getAlarm()) === null) await this.ctx.storage.setAlarm(code.expiresAt);
    for (const socket of this.ctx.getWebSockets()) socket.send(JSON.stringify(code));
    return new Response(null, { status: 204 });
  }

  async dropOldestBeyondLimit() {
    const stored = [...(await this.ctx.storage.list({ prefix: "code:" }))];
    if (stored.length <= MAX_PENDING_CODES) return;
    const oldestFirst = stored.sort(([, a], [, b]) => a.receivedAt - b.receivedAt);
    await this.ctx.storage.delete(oldestFirst.slice(0, stored.length - MAX_PENDING_CODES).map(([key]) => key));
  }

  async pendingCodes() {
    const stored = await this.ctx.storage.list({ prefix: "code:" });
    return [...stored.values()].filter((code) => code.expiresAt > Date.now());
  }

  async alarm() {
    const stored = await this.ctx.storage.list({ prefix: "code:" });
    const now = Date.now();
    const expiredKeys = [...stored].filter(([, code]) => code.expiresAt <= now).map(([key]) => key);
    await this.ctx.storage.delete(expiredKeys);
    const remaining = [...stored.values()].filter((code) => code.expiresAt > now);
    if (remaining.length > 0) await this.ctx.storage.setAlarm(Math.min(...remaining.map((code) => code.expiresAt)));
  }

  webSocketMessage() {} // the Mac only listens

  webSocketClose(socket) {
    socket.close(1000, "closing");
  }
}

function inbox(env) {
  return env.INBOX.get(env.INBOX.idFromName("inbox"));
}

async function isAuthorized(request, env) {
  const token = (request.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token || typeof env.DEVICE_TOKEN_SHA256 !== "string") return false;
  const presented = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token)));
  const expected = Uint8Array.from(env.DEVICE_TOKEN_SHA256.match(/../g) ?? [], (hex) => parseInt(hex, 16));
  return presented.length === expected.length && crypto.subtle.timingSafeEqual(presented, expected);
}

async function readRaw(stream) {
  const reader = stream.getReader();
  const chunks = [];
  let size = 0;
  while (size < MAX_RAW_BYTES) {
    const { done, value } = await reader.read();
    if (done) break;
    chunks.push(value);
    size += value.length;
  }
  await reader.cancel();
  const bytes = new Uint8Array(size);
  chunks.reduce((offset, chunk) => (bytes.set(chunk, offset), offset + chunk.length), 0);
  return bytesToLatin1(bytes.subarray(0, MAX_RAW_BYTES));
}
