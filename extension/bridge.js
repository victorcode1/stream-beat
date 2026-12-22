// Puente entre la web de StreamBeat y la extensión. La página solo recibe
// respuestas de YouTube: nunca ve las cookies de la sesión.
const PAGE = "streambeat-web";
const EXTENSION = "streambeat-extension";

document.documentElement.dataset.streambeatExtension =
  chrome.runtime.getManifest().version;

window.addEventListener("message", async (event) => {
  if (event.source !== window || event.origin !== location.origin) return;
  if (typeof event.data !== "string") return;

  let message;
  try {
    message = JSON.parse(event.data);
  } catch {
    return;
  }
  if (message?.source !== PAGE) return;

  let reply;
  try {
    reply = await chrome.runtime.sendMessage({
      type: message.type,
      payload: message.payload,
    });
  } catch (error) {
    // Por ejemplo, si la extensión se actualizó con la página abierta.
    reply = { error: String(error) };
  }
  window.postMessage(
    JSON.stringify({ source: EXTENSION, id: message.id, reply }),
    location.origin,
  );
});
