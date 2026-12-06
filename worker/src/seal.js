// Seals a payload so only the Mac can open it: ephemeral X25519 key agreement with the Mac's
// public key, HKDF-SHA256, then AES-256-GCM. The Mac mirrors this with CryptoKit.
// X25519 isn't post-quantum, which is fine here: a code is worthless minutes after it arrives.

const INFO = new TextEncoder().encode("personal-tools email-otp v1");
const NONCE_BYTES = 12;

export async function sealForRecipient(payload, recipientPublicKeyBase64) {
  const recipientPublicKey = base64ToBytes(recipientPublicKeyBase64);
  const ephemeral = await crypto.subtle.generateKey({ name: "X25519" }, true, ["deriveBits"]);
  const ephemeralPublicKey = new Uint8Array(await crypto.subtle.exportKey("raw", ephemeral.publicKey));
  const messageKey = await deriveMessageKey(ephemeral.privateKey, { recipientPublicKey, ephemeralPublicKey });
  const nonce = crypto.getRandomValues(new Uint8Array(NONCE_BYTES));
  const plaintext = new TextEncoder().encode(JSON.stringify(payload));
  const ciphertext = await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce, additionalData: INFO }, messageKey, plaintext);
  return {
    v: 1,
    epk: bytesToBase64(ephemeralPublicKey),
    nonce: bytesToBase64(nonce),
    ct: bytesToBase64(new Uint8Array(ciphertext)),
  };
}

async function deriveMessageKey(ephemeralPrivateKey, { recipientPublicKey, ephemeralPublicKey }) {
  const recipient = await crypto.subtle.importKey("raw", recipientPublicKey, { name: "X25519" }, false, []);
  const sharedSecret = await crypto.subtle.deriveBits({ name: "X25519", public: recipient }, ephemeralPrivateKey, 256);
  const hkdfKey = await crypto.subtle.importKey("raw", sharedSecret, "HKDF", false, ["deriveKey"]);
  const salt = new Uint8Array([...ephemeralPublicKey, ...recipientPublicKey]);
  return crypto.subtle.deriveKey(
    { name: "HKDF", hash: "SHA-256", salt, info: INFO },
    hkdfKey,
    { name: "AES-GCM", length: 256 },
    false,
    ["encrypt"],
  );
}

export function base64ToBytes(base64) {
  return Uint8Array.from(atob(base64), (character) => character.charCodeAt(0));
}

export function bytesToBase64(bytes) {
  return btoa(String.fromCharCode(...bytes));
}
