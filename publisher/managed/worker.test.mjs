import assert from "node:assert/strict";
import test from "node:test";
import { handle } from "./worker.mjs";

const origin = "https://gateway.example.invalid";
const ids = { MICRO_PANDORA_APP_ID: "fixture-app", MICRO_PANDORA_APP_SECRET: "fixture-only" };
const noNetwork = () => { throw new Error("Unexpected outbound request"); };

function request(path, data, env, upstream = noNetwork) {
  const get = data === undefined;
  return handle(new Request(origin + path, {
    method: get ? "GET" : "POST",
    ...(get ? {} : { body: JSON.stringify(data), headers: { "Content-Type": "application/json" } }),
  }), env, upstream);
}

test("health and sign-in report missing configuration without contacting Pandora", async () => {
  for (const [path, data] of [["/healthz", undefined], ["/v1/device", {}]]) {
    const response = await request(path, data, {});
    assert.equal(response.status, 503);
    assert.deepEqual(await response.json(), { error: "sign_in_unavailable" });
  }
  assert.deepEqual(await (await request("/healthz", undefined, ids)).json(), { status: "ready" });
});

test("device pairing exposes only the validated response fields", async () => {
  const urls = [];
  const response = await request("/v1/device", {}, ids, (url, options) => {
    urls.push(url);
    assert.equal(options.redirect, "error");
    assert.equal(options.body.toString(), "scope=webapi");
    assert.equal(atob(options.headers.Authorization.split(" ")[1]), "fixture-app:fixture-only");
    return Response.json({ verification_uri: "https://www.pandora.com/activate",
      verification_uri_complete: "https://pandora.com@example.invalid/activate", user_code: "TEST1234",
      device_code: "fixture-device", expires_in: 60, interval: 5, private_detail: "fixture-only" });
  });
  assert.deepEqual(urls, ["https://www.pandora.com/oauth/v1/device"]);
  assert.equal(response.headers.get("Cache-Control"), "no-store");
  assert.deepEqual(await response.json(), { client_id: "fixture-app", verification_uri: "https://www.pandora.com/activate",
    user_code: "TEST1234", device_code: "fixture-device", expires_in: 60, interval: 5 });
});

test("renewal and sign-out use the fixed Pandora endpoints", async () => {
  const renew = await request("/v1/refresh", { refresh_token: "first.refresh" }, ids, (url, options) => {
    assert.equal(url, "https://www.pandora.com/oauth/v1/token");
    assert.equal(options.body.toString(), "grant_type=refresh_token&refresh_token=first.refresh");
    return Response.json({ authToken: "second.access", refresh_token: "second.refresh", expires_in: 60, token_type: "Bearer" });
  });
  assert.deepEqual(await renew.json(), { access_token: "second.access", refresh_token: "second.refresh",
    expires_in: 60, token_type: "Bearer" });
  const signout = await request("/v1/revoke", { refresh_token: "second.refresh" }, ids, (url, options) => {
    assert.equal(url, "https://www.pandora.com/oauth/v1/revoke");
    assert.equal(options.body.toString(), "token=second.refresh");
    return new Response(null, { status: 200 });
  });
  assert.deepEqual(await signout.json(), { signed_out: true });
});

test("rejects client-controlled destinations, query strings and oversized bodies", async () => {
  for (const [path, data] of [
    ["/v1/device", { url: "https://example.invalid/" }],
    ["/v1/device?scope=other", {}],
    ["/v1/refresh", { refresh_token: "x".repeat(18 * 1024) }],
    ["/v1/revoke", { refresh_token: "first.refresh", target: "other" }],
  ]) {
    assert.equal((await request(path, data, ids)).status, 400);
  }
});
