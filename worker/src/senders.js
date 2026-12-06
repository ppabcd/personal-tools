// Which addresses may forward mail into the relay. The list lives in the Durable Object so the
// Mac can change it any time; the ALLOWED_SENDERS binding only seeds it at deploy time.

import { addressIn, normalizeAddress } from "./mail.js";

export const MAX_SENDERS = 20;
const MAX_ADDRESS_LENGTH = 254;
const ADDRESS = /^[^@\s,]+@[^@\s,]+\.[^@\s,]+$/;
// Gmail confirms a new forwarding address by mailing a code to it; letting that one sender through
// is what lets the app show the confirmation code during setup.
const GMAIL_CONFIRMATION_SENDER = "forwarding-noreply@google.com";
const CLOUDFLARE_AUTHSERV_ID = "mx.cloudflare.net";

/// Returns the cleaned list, or null when the input isn't an acceptable sender list.
export function validSenderList(value) {
  if (!Array.isArray(value) || value.length === 0 || value.length > MAX_SENDERS) return null;
  const cleaned = value.map((address) => (typeof address === "string" ? address.trim().toLowerCase() : ""));
  const allValid = cleaned.every((address) => address.length <= MAX_ADDRESS_LENGTH && ADDRESS.test(address));
  return allValid ? [...new Set(cleaned)] : null;
}

export function seededSenderList(bindingValue) {
  return validSenderList((bindingValue ?? "").split(",")) ?? [];
}

export function isGmailForwardingConfirmation({ envelopeFrom, headerFrom }) {
  const headerSender = normalizeAddress(addressIn(headerFrom));
  const envelopeDomain = normalizeAddress(envelopeFrom).split("@")[1] ?? "";
  const isGoogleDomain = envelopeDomain === "google.com" || envelopeDomain.endsWith(".google.com");
  return headerSender === GMAIL_CONFIRMATION_SENDER && isGoogleDomain;
}

export function isAllowedSender(senders, allowedSenders) {
  const envelopeSender = normalizeAddress(senders.envelopeFrom);
  if (!envelopeSender || !isSenderAuthenticated(senders)) return false;
  return allowedSenders.map(normalizeAddress).includes(envelopeSender) || isGmailForwardingConfirmation(senders);
}

// The envelope sender alone is whatever the sending server claims. Cloudflare's receiving server
// records SPF and DKIM results in the topmost (ARC-)Authentication-Results header; when it is there,
// the envelope domain must have passed one of them. Headers lower down could be written by anyone.
// Without a Cloudflare result there is nothing trustworthy to check, so the allowlist alone decides.
export function isSenderAuthenticated({ envelopeFrom, authenticationResults }) {
  const topmost = authenticationResults ?? "";
  const clauses = topmost.toLowerCase().split(";").map((clause) => clause.trim());
  if (!clauses.slice(0, 2).some((clause) => clause === CLOUDFLARE_AUTHSERV_ID)) return true;
  const domain = normalizeAddress(envelopeFrom).split("@")[1];
  if (!domain) return false;
  return clauses.some((clause) => passesFor(clause, "spf=pass", "smtp.mailfrom", domain)
    || passesFor(clause, "dkim=pass", "header.d", domain) || passesFor(clause, "dkim=pass", "header.i", domain));
}

function passesFor(clause, result, property, domain) {
  if (!clause.startsWith(result)) return false;
  const value = new RegExp(`\\b${property.replace(".", "\\.")}=([^\\s;]+)`).exec(clause)?.[1] ?? "";
  const valueDomain = value.slice(value.lastIndexOf("@") + 1);
  return valueDomain === domain;
}
