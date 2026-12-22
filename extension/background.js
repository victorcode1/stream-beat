import {
  MUSIC_ORIGIN,
  authorization,
  isAllowedRequest,
  siteOf,
} from "./youtube.js";

const LOGIN_URL =
  "https://accounts.google.com/ServiceLogin?service=youtube&passive=true" +
  "&continue=https%3A%2F%2Fmusic.youtube.com%2F";
const LOGIN_KEY = "login";

// YouTube rechaza los pedidos cuyo `Origin` sea el de una extensión. La regla
// solo toca los pedidos que hace esta extensión, no los de tus pestañas.
const originRules = chrome.declarativeNetRequest.updateSessionRules({
  removeRuleIds: [1, 2],
  addRules: [
    originRule(1, MUSIC_ORIGIN, ["music.youtube.com", "s.youtube.com"]),
    originRule(2, "https://www.youtube.com", ["www.youtube.com"]),
  ],
});

function originRule(id, origin, requestDomains) {
  return {
    id,
    action: {
      type: "modifyHeaders",
      requestHeaders: [{ header: "origin", operation: "set", value: origin }],
    },
    condition: {
      initiatorDomains: [chrome.runtime.id],
      requestDomains,
      resourceTypes: ["xmlhttprequest"],
    },
  };
}

const handlers = { login, loginStatus, request };

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  const handler = Object.hasOwn(handlers, message?.type)
    ? handlers[message.type]
    : null;
  if (!handler) {
    sendResponse({ error: "unknown message" });
    return false;
  }
  handler(message.payload ?? {}, sender).then(sendResponse, (error) =>
    sendResponse({ error: String(error) }),
  );
  return true;
});

async function sessionId() {
  for (const name of ["SAPISID", "__Secure-3PAPISID"]) {
    const cookie = await chrome.cookies.get({ url: MUSIC_ORIGIN, name });
    if (cookie?.value) return cookie.value;
  }
  return null;
}

// Inicio de sesión. El estado vive en `storage.session` porque Chrome puede
// apagar este script mientras el usuario escribe su contraseña.

async function readLogin() {
  return (await chrome.storage.session.get(LOGIN_KEY))[LOGIN_KEY];
}

function saveLogin(login) {
  return chrome.storage.session.set({ [LOGIN_KEY]: login });
}

/** Con sesión abierta conecta al momento; con `force` siempre la pide. */
async function login({ force = false }, sender) {
  if (!force && (await sessionId())) return { status: "connected" };
  const tab = await chrome.tabs.create({
    url: LOGIN_URL,
    openerTabId: sender.tab?.id,
  });
  await saveLogin({
    status: "pending",
    tabId: tab.id,
    appTabId: sender.tab?.id,
  });
  return { status: "pending" };
}

async function loginStatus() {
  return { status: (await readLogin())?.status ?? "cancelled" };
}

chrome.tabs.onUpdated.addListener(async (tabId, change, tab) => {
  if (change.status !== "complete") return;
  const current = await readLogin();
  if (current?.status !== "pending" || current.tabId !== tabId) return;
  if (!tab.url?.startsWith(`${MUSIC_ORIGIN}/`) || !(await sessionId())) return;

  await saveLogin({ ...current, status: "connected" });
  if (current.appTabId !== undefined) {
    await chrome.tabs
      .update(current.appTabId, { active: true })
      .catch(() => {});
  }
  await chrome.tabs.remove(tabId).catch(() => {});
});

chrome.tabs.onRemoved.addListener(async (tabId) => {
  const current = await readLogin();
  if (current?.status !== "pending" || current.tabId !== tabId) return;
  await saveLogin({ ...current, status: "cancelled" });
});

/** Hace el pedido desde aquí: con la sesión solo si `signedIn`. */
async function request({ method, url, headers = {}, body, signedIn }) {
  if (!isAllowedRequest(method, url)) throw new Error("request not allowed");
  await originRules;

  const sent = {};
  for (const name of ["content-type", "accept-language"]) {
    if (headers[name]) sent[name] = headers[name];
  }
  if (signedIn) {
    const id = await sessionId();
    // Lo mismo que responde YouTube con la sesión cerrada.
    if (!id) return { status: 401, body: "" };
    const site = siteOf(url);
    sent["authorization"] = await authorization(id, site);
    sent["x-origin"] = site;
    sent["x-goog-authuser"] = "0";
  }
  const response = await fetch(url, {
    method,
    headers: sent,
    body: method === "POST" ? body : undefined,
    credentials: signedIn ? "include" : "omit",
  });
  return { status: response.status, body: await response.text() };
}
