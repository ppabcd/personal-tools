// Finds the one-time code in an email. Scores every code-shaped token by how close it sits to
// words like "code" / "kode" / "verification", so order numbers, prices and years lose.

const MAX_LINES = 400;
const MIN_SCORE = 5;

const KEYWORD = new RegExp(
  "\\b(code|kode|otp|verification|verify|verifikasi|one[- ]?time|passcode|pin|security|"
    + "confirmation|konfirmasi|token|sign[- ]?in|log[- ]?in|masuk)\\b",
  "i",
);
const NOT_A_CODE_CONTEXT = /\b(rp|idr|usd|total|amount|jumlah|harga|order|pesanan|invoice|phone|telp|hp|no\.?)\b/i;

// 123 456 / 123-456, 4–10 digits, or 6–8 uppercase letters and digits (at least one of each).
// Not glued to other characters, so prices (1.000), times, phone numbers and URLs don't match.
const CANDIDATE = new RegExp(
  "(?<![\\w$#.,/+-])"
    + "(\\d{3}[ -]\\d{3}|\\d{4,10}|(?=[A-Z0-9]*\\d)(?=[A-Z0-9]*[A-Z])[A-Z0-9]{6,8})"
    + "(?![\\w,/-]|\\.\\w)",
  "g",
);

/// Subject and plain text first; the HTML version only when they had no code.
export function codeInMail(mail) {
  return extractCode(mail.subject, mail.plainText) ?? extractCode(mail.subject, mail.htmlText());
}

export function extractCode(subject, text) {
  const bodyLines = text.split(/\n/).map((line) => line.trim()).filter(Boolean);
  const lines = [subject.trim(), ...bodyLines].slice(0, MAX_LINES);
  let best = null;
  lines.forEach((line, index) => {
    for (const match of line.matchAll(CANDIDATE)) {
      const score = scoreCandidate(match[1], { line, previousLine: lines[index - 1] ?? "", isSubject: index === 0 });
      if (score >= MIN_SCORE && score > (best?.score ?? -Infinity)) best = { code: compact(match[1]), score };
    }
  });
  return best?.code ?? null;
}

function scoreCandidate(candidate, { line, previousLine, isSubject }) {
  const digitsOnly = compact(candidate);
  return keywordScore(line, previousLine) + shapeScore(digitsOnly) + (isSubject ? 1 : 0) - contextPenalty(digitsOnly, line);
}

function keywordScore(line, previousLine) {
  if (KEYWORD.test(line)) return 5;
  return KEYWORD.test(previousLine) ? 3 : 0;
}

function shapeScore(candidate) {
  if (/^\d{6}$/.test(candidate)) return 3;
  if (/^\d{4,8}$/.test(candidate)) return 2;
  return 0;
}

function contextPenalty(candidate, line) {
  const looksLikeYear = /^(19|20)\d{2}$/.test(candidate);
  return (looksLikeYear ? 4 : 0) + (NOT_A_CODE_CONTEXT.test(line) ? 3 : 0);
}

function compact(candidate) {
  return candidate.replace(/[ -]/g, "");
}

// Gmail now confirms a new forwarding address with a link only. Just for that one email, the
// link is passed on, and only if it points at Google's own mail settings.
const GMAIL_CONFIRMATION_LINK = /https:\/\/(?:mail-settings|mail)\.google\.com\/mail\/[^\s"'<>]+/;

export function gmailConfirmationLink(mail) {
  const found = GMAIL_CONFIRMATION_LINK.exec(mail.plainText) ?? GMAIL_CONFIRMATION_LINK.exec(mail.htmlSource);
  return found ? found[0].replace(/&amp;/g, "&") : null;
}
