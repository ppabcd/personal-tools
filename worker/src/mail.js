// Minimal RFC 5322 / MIME reader: just enough to get the sender, the subject and readable text
// out of an OTP email. The raw message is handled as a latin1 string (one char per byte) so
// every part can be re-decoded with its own transfer encoding and charset.

const MAX_PART_DEPTH = 4;
const LATIN1_CHUNK = 8192;

export function bytesToLatin1(bytes) {
  let text = "";
  for (let start = 0; start < bytes.length; start += LATIN1_CHUNK) {
    text += String.fromCharCode(...bytes.subarray(start, start + LATIN1_CHUNK));
  }
  return text;
}

// Plain-text parts are read first; HTML is only converted when asked for, because turning a big
// HTML email into text is the most CPU this Worker spends (the Free plan allows 10 ms per email).
export function parseMail(raw) {
  const { headers, body } = splitMessage(raw);
  const parts = { plain: [], html: [] };
  collectTextParts(headers, body, { depth: 0, parts });
  return {
    from: decodeHeaderWords(headers.get("from") ?? ""),
    subject: decodeHeaderWords(headers.get("subject") ?? ""),
    plainText: parts.plain.join("\n"),
    htmlText: () => parts.html.map(htmlToText).join("\n"),
    htmlSource: parts.html.join("\n"),
  };
}

// Header values are cut to this before any pattern runs on them, so a crafted header can't make
// the regexes below take time in proportion to its length squared.
const MAX_HEADER_VALUE = 998;

export function displaySender(from) {
  const header = from.slice(0, MAX_HEADER_VALUE);
  const named = /^\s*"?([^"<]+?)"?\s*</.exec(header);
  if (named) return named[1].trim();
  return addressIn(header);
}

export function addressIn(headerValue) {
  const header = headerValue.slice(0, MAX_HEADER_VALUE);
  const bracketed = /<([^<>]+)>/.exec(header);
  return (bracketed ? bracketed[1] : header).trim();
}

// Control and bidirectional-override characters could disguise a subject or sender in a notification.
export function displayable(text) {
  return text.replace(/[\u0000-\u001f\u007f-\u009f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, " ").trim();
}

// Gmail forwards with an envelope sender like name+caf_=otp=example.com@gmail.com and ignores dots.
// Anything but one plain local@domain (quoted parts, a second "@") normalizes to "", which no list holds.
export function normalizeAddress(address) {
  const parts = address.trim().toLowerCase().split("@");
  if (parts.length !== 2 || parts.some((part) => part === "" || /["\\\s]/.test(part))) return "";
  const [localPart, domain] = parts;
  // Google adds "+caf_=…" when it forwards, for Gmail and Google Workspace domains alike.
  const forwarder = localPart.split("+caf_=")[0];
  const isGmail = domain === "gmail.com" || domain === "googlemail.com";
  // Other +tags and dots are folded only for Gmail: elsewhere they may name a different mailbox.
  return isGmail ? `${forwarder.split("+")[0].replaceAll(".", "")}@${domain}` : `${forwarder}@${domain}`;
}

// The first (ARC-)Authentication-Results header, unfolded: the one the receiving server added last.
export function topmostAuthenticationResults(raw) {
  const head = raw.slice(0, /\r?\n\r?\n/.exec(raw)?.index ?? raw.length);
  const match = /^(?:arc-)?authentication-results:[ \t]*(.*(?:\r?\n[ \t].*)*)/im.exec(head);
  return match ? match[1].replace(/\r?\n[ \t]+/g, " ") : "";
}

function splitMessage(raw) {
  const separator = /\r?\n\r?\n/.exec(raw);
  if (!separator) return { headers: parseHeaders(raw), body: "" };
  return {
    headers: parseHeaders(raw.slice(0, separator.index)),
    body: raw.slice(separator.index + separator[0].length),
  };
}

function parseHeaders(head) {
  const headers = new Map();
  const unfolded = head.replace(/\r?\n[ \t]+/g, " ");
  for (const line of unfolded.split(/\r?\n/)) {
    const colon = line.indexOf(":");
    const name = line.slice(0, colon).trim().toLowerCase();
    if (colon > 0 && !headers.has(name)) headers.set(name, line.slice(colon + 1).trim());
  }
  return headers;
}

function collectTextParts(headers, body, { depth, parts }) {
  const contentType = headers.get("content-type") ?? "text/plain";
  if (/^multipart\//i.test(contentType)) return collectMultipart(contentType, body, { depth, parts });
  if (!/^text\/(plain|html)/i.test(contentType)) return;
  const decoded = decodeBody(body, headers.get("content-transfer-encoding") ?? "", charsetOf(contentType));
  (/^text\/html/i.test(contentType) ? parts.html : parts.plain).push(decoded);
}

function collectMultipart(contentType, body, { depth, parts }) {
  const boundary = /boundary="?([^";]+)"?/i.exec(contentType)?.[1];
  if (!boundary || depth >= MAX_PART_DEPTH) return;
  body
    .split(`--${boundary}`)
    .slice(1)
    .filter((part) => !part.startsWith("--"))
    .map((part) => splitMessage(part.replace(/^\r?\n/, "")))
    .forEach((part) => collectTextParts(part.headers, part.body, { depth: depth + 1, parts }));
}

function charsetOf(contentType) {
  return /charset="?([^";\s]+)"?/i.exec(contentType)?.[1] ?? "utf-8";
}

function decodeBody(body, transferEncoding, charset) {
  if (/base64/i.test(transferEncoding)) return decodeCharset(base64Bytes(body), charset);
  if (/quoted-printable/i.test(transferEncoding)) return decodeCharset(quotedPrintableBytes(body), charset);
  return decodeCharset(latin1Bytes(body), charset);
}

function decodeHeaderWords(value) {
  const joined = value.replace(/\?=\s+=\?/g, "?==?");
  const plain = decodeCharset(latin1Bytes(joined), "utf-8");
  return plain.replace(/=\?([^?]+)\?([BbQq])\?([^?]*)\?=/g, (_, charset, encoding, text) => {
    const bytes = /b/i.test(encoding) ? base64Bytes(text) : quotedPrintableBytes(text.replace(/_/g, " "));
    return decodeCharset(bytes, charset);
  });
}

function htmlToText(html) {
  return withoutHiddenBlocks(html)
    .replace(/<br\s*\/?>|<\/(p|div|tr|td|th|h\d|li|table)>/gi, "\n")
    .replace(/<[^<>]*>/g, " ")
    .replace(/&nbsp;/gi, " ")
    .replace(/&amp;/gi, "&")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&quot;/gi, '"')
    .replace(/&#(\d{1,7});/g, (_, number) => (Number(number) <= 0x10ffff ? String.fromCodePoint(Number(number)) : " "))
    .replace(/[ \t]+/g, " ");
}

// Drops <style>, <script> and <head> blocks in one forward pass (a lazy regex with a backreference
// would rescan to the end for every unclosed opening tag).
function withoutHiddenBlocks(html) {
  const lower = html.toLowerCase();
  let kept = "";
  let position = 0;
  while (position < html.length) {
    const opening = /<(style|script|head)\b/g;
    opening.lastIndex = position;
    const found = opening.exec(lower);
    if (!found) break;
    kept += html.slice(position, found.index) + " ";
    const closing = lower.indexOf(`</${found[1]}>`, found.index);
    position = closing === -1 ? html.length : closing + found[1].length + 3;
  }
  return kept + html.slice(position);
}

function latin1Bytes(text) {
  return Uint8Array.from(text, (character) => character.charCodeAt(0) & 0xff);
}

function base64Bytes(text) {
  try {
    return latin1Bytes(atob(text.replace(/[^A-Za-z0-9+/=]/g, "")));
  } catch {
    return new Uint8Array(); // a damaged part simply contributes no text
  }
}

function quotedPrintableBytes(text) {
  const joined = text.replace(/=\r?\n/g, "");
  const bytes = [];
  for (let index = 0; index < joined.length; index += 1) {
    const hex = joined[index] === "=" ? joined.slice(index + 1, index + 3) : "";
    const isEscape = /^[0-9A-Fa-f]{2}$/.test(hex);
    bytes.push(isEscape ? parseInt(hex, 16) : joined.charCodeAt(index) & 0xff);
    index += isEscape ? 2 : 0;
  }
  return Uint8Array.from(bytes);
}

function decodeCharset(bytes, charset) {
  try {
    return new TextDecoder(charset).decode(bytes);
  } catch {
    return new TextDecoder("utf-8").decode(bytes); // unknown charset label: best effort
  }
}
