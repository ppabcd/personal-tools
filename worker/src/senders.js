// Which addresses may forward mail into the relay. The list lives in the Durable Object so the
// Mac can change it any time; the ALLOWED_SENDERS binding only seeds it at deploy time.

import { addressIn, normalizeAddress } from "./mail.js";

export const MAX_SENDERS = 20;
const MAX_ADDRESS_LENGTH = 254;
const ADDRESS = /^[^@\s,]+@[^@\s,]+\.[^@\s,]+$/;
// Gmail confirms a new forwarding address by mailing a code to it; letting that one sender through
// is what lets the app show the confirmation code during setup.
const GMAIL_CONFIRMATION_SENDER = "forwarding-noreply@google.com";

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
  return allowedSenders.map(normalizeAddress).includes(envelopeSender) || isGmailForwardingConfirmation(senders);
}
