import assert from "node:assert/strict";
import { test } from "node:test";

import { authorization, isAllowedRequest, siteOf } from "./youtube.js";

const api = "https://music.youtube.com/youtubei/v1";

test("solo acepta los pedidos que usa la app", () => {
  assert.ok(isAllowedRequest("POST", `${api}/browse?prettyPrint=false`));
  assert.ok(isAllowedRequest("POST", `${api}/like/like`));
  assert.ok(
    isAllowedRequest("GET", "https://s.youtube.com/api/stats/playback?cpn=a"),
  );

  assert.ok(!isAllowedRequest("GET", `${api}/browse`));
  assert.ok(!isAllowedRequest("POST", `${api}/account/delete`));
  assert.ok(!isAllowedRequest("POST", `${api}/browse/../account/delete`));
  assert.ok(!isAllowedRequest("GET", "https://music.youtube.com/"));
  assert.ok(
    !isAllowedRequest(
      "POST",
      "https://music.youtube.com.evil.com/youtubei/v1/browse",
    ),
  );
  assert.ok(!isAllowedRequest("POST", "no es una url"));
});

test("el historial se firma como YouTube Music", () => {
  assert.equal(
    siteOf("https://s.youtube.com/api/stats/playback"),
    "https://music.youtube.com",
  );
  assert.equal(
    siteOf("https://www.youtube.com/youtubei/v1/search"),
    "https://www.youtube.com",
  );
});

test("firma con segundos, sesión y sitio", async () => {
  const { createHash } = await import("node:crypto");
  const digest = createHash("sha1")
    .update("1700000000 abc https://music.youtube.com")
    .digest("hex");
  assert.equal(
    await authorization("abc", "https://music.youtube.com", 1700000000999),
    `SAPISIDHASH 1700000000_${digest}`,
  );
});
