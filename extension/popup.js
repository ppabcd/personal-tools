// Asks the Personal Tools Mac app for the 2FA code of the current site. The app does the copying
// (to its concealed, self-clearing clipboard), so codes and secrets never enter the browser.

const HOST = "id.rezajuliandri.personaltools";
const CLOSE_AFTER_COPY_MS = 900;

const elements = {
  site: document.getElementById("site"),
  status: document.getElementById("status"),
  search: document.getElementById("search"),
  accounts: document.getElementById("accounts"),
  rememberRow: document.getElementById("remember-row"),
  remember: document.getElementById("remember"),
  rememberSite: document.getElementById("remember-site"),
};

let pageURL = "";
let offeredAccounts = [];

start();

async function start() {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  pageURL = tab?.url ?? "";
  if (!/^https?:/.test(pageURL)) return showStatus("Open a website first.", "failure");
  elements.site.textContent = new URL(pageURL).hostname.replace(/^www\./, "");
  showReply(await ask({ type: "codeForSite", url: pageURL }));
}

function ask(message) {
  return chrome.runtime.sendNativeMessage(HOST, message).catch((error) => ({
    status: "error",
    message: `Personal Tools isn't reachable (${error.message}). Open the app, then Settings → Browser Extension.`,
  }));
}

function showReply(reply) {
  if (reply.status === "copied") return showCopied(reply.account);
  if (reply.status === "choose") return offerAccounts(reply, choosePrompt(reply));
  if (reply.status === "noMatch") return offerAccounts(reply, "No account matches this site yet. Pick one:");
  showStatus(reply.message ?? "Something went wrong.", "failure");
}

// A guess from the account name is never copied by itself: a lookalike domain could make the same guess.
function choosePrompt(reply) {
  return reply.accounts.length === 1
    ? "Is this the account for this site? Click it to copy the code:"
    : "Several accounts match. Pick one:";
}

function showCopied(account) {
  showStatus(`Copied ${account.issuer || account.name} code ✓`, "success");
  elements.accounts.hidden = true;
  elements.search.hidden = true;
  elements.rememberRow.hidden = true;
  setTimeout(() => window.close(), CLOSE_AFTER_COPY_MS);
}

function offerAccounts(reply, prompt) {
  showStatus(prompt);
  offeredAccounts = reply.accounts;
  elements.rememberSite.textContent = reply.site;
  elements.rememberRow.hidden = false;
  // Off by default: remembering is what later copies without asking, so it should be a deliberate tick.
  elements.remember.checked = false;
  elements.search.hidden = offeredAccounts.length < 6;
  elements.search.oninput = () => listAccounts(elements.search.value);
  listAccounts("");
}

function listAccounts(query) {
  const needle = query.trim().toLowerCase();
  const visible = offeredAccounts.filter((account) =>
    `${account.issuer} ${account.name}`.toLowerCase().includes(needle));
  elements.accounts.replaceChildren(...visible.map(accountItem));
  elements.accounts.hidden = false;
  elements.accounts.querySelector("button")?.focus();
}

function accountItem(account, index) {
  const button = document.createElement("button");
  button.append(textSpan("issuer", account.issuer || account.name), textSpan("name", account.issuer ? account.name : ""));
  if (index < 9) button.append(textSpan("shortcut", `Press ${index + 1}`));
  button.onclick = () => copyCode(account);
  const item = document.createElement("li");
  item.append(button);
  return item;
}

function textSpan(className, text) {
  const span = document.createElement("span");
  span.className = className;
  span.textContent = text; // textContent, never innerHTML: account names are user data
  return span;
}

async function copyCode(account) {
  showStatus("Copying…");
  const rememberSite = elements.remember.checked;
  showReply(await ask({ type: "copyCode", accountID: account.id, url: pageURL, rememberSite }));
}

function showStatus(text, tone = "") {
  elements.status.textContent = text;
  elements.status.className = tone;
}

document.addEventListener("keydown", (event) => {
  const number = Number(event.key);
  if (document.activeElement === elements.search || !(number >= 1 && number <= 9)) return;
  elements.accounts.querySelectorAll("button")[number - 1]?.click();
});
