// Reglas puras de los pedidos a YouTube, sin APIs de Chrome.

export const MUSIC_ORIGIN = "https://music.youtube.com";

const API_ORIGINS = [MUSIC_ORIGIN, "https://www.youtube.com"];
const API_PREFIX = "/youtubei/v1/";

/** Lo único que la web puede pedir: lo mismo que usa la app. */
const API_ENDPOINTS = new Set([
  "account/account_menu",
  "browse",
  "browse/edit_playlist",
  "like/like",
  "like/removelike",
  "music/get_search_suggestions",
  "next",
  "player",
  "playlist/create",
  "playlist/delete",
  "search",
  "subscription/subscribe",
  "subscription/unsubscribe",
]);

const HISTORY_ORIGINS = [...API_ORIGINS, "https://s.youtube.com"];
const HISTORY_PATH = "/api/stats/playback";

export function isAllowedRequest(method, rawUrl) {
  if (!URL.canParse(rawUrl)) return false;
  const url = new URL(rawUrl);
  if (method === "GET") {
    return (
      HISTORY_ORIGINS.includes(url.origin) && url.pathname === HISTORY_PATH
    );
  }
  return (
    method === "POST" &&
    API_ORIGINS.includes(url.origin) &&
    url.pathname.startsWith(API_PREFIX) &&
    API_ENDPOINTS.has(url.pathname.slice(API_PREFIX.length))
  );
}

/** Sitio que firma el pedido; el historial (s.youtube.com) es de Music. */
export function siteOf(rawUrl) {
  const { origin } = new URL(rawUrl);
  return API_ORIGINS.includes(origin) ? origin : MUSIC_ORIGIN;
}

/** Firma de sesión de YouTube, igual que `YouTubeMusicCookie` en la app. */
export async function authorization(sapisid, site, now = Date.now()) {
  const seconds = Math.floor(now / 1000);
  const text = new TextEncoder().encode(`${seconds} ${sapisid} ${site}`);
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-1", text));
  const hex = Array.from(digest, (byte) => byte.toString(16).padStart(2, "0"));
  return `SAPISIDHASH ${seconds}_${hex.join("")}`;
}
