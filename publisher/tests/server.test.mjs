import assert from "node:assert/strict";
import { Readable } from "node:stream";
import test from "node:test";
import { MAX_REQUEST_BYTES } from "../managed/worker.mjs";
import { createGateway } from "../server.mjs";

const env = { MICRO_PANDORA_APP_ID: "fixture-app", MICRO_PANDORA_APP_SECRET: "fixture-only" };

// Call Node's HTTP request listener with the same incoming stream and header interface.
async function send(server, path, chunks = [], headers = {}, method = "POST") {
  const incoming = Readable.from(chunks.map(chunk => Buffer.from(chunk)));
  Object.assign(incoming, { url: path, method, headers: { "content-type": "application/json", ...headers } });
  const outgoing = {
    writeHead(status, responseHeaders) { this.status = status; this.headers = responseHeaders; return this; },
    end(body) { this.body = JSON.parse(String(body)); },
  };
  await server.listeners("request")[0](incoming, outgoing);
  return outgoing;
}

test("the HTTP adapter serves the shared handler and forwards only its reply", async () => {
  const upstream = async (url, options) => {
    assert.equal(url, "https://www.pandora.com/oauth/v1/revoke");
    assert.equal(options.body.get("token"), "fixture.refresh");
    assert.equal(options.headers.Authorization, "Basic " + btoa("fixture-app:fixture-only"));
    return Response.json({});
  };
  const gateway = createGateway(env, upstream);
  assert.deepEqual((await send(gateway, "/healthz", [], {}, "GET")).body, {status: "ready"});
  const response = await send(gateway, "/v1/revoke", ['{"refresh_', 'token":"fixture.refresh"}']);
  assert.equal(response.status, 200);
  assert.equal(response.headers["cache-control"], "no-store");
  assert.deepEqual(response.body, { signed_out: true });
});

test("incoming body, connection and deadline limits apply before contacting Pandora", async () => {
  assert.throws(() => createGateway({}), /approved Pandora application/);
  const gateway = createGateway(env, () => { throw new Error("Unexpected Pandora request"); });
  assert.equal(gateway.maxConnections, 32);
  assert.equal(gateway.requestTimeout, 15_000);
  const tooLarge = await send(gateway, "/v1/device", [], { "content-length": String(MAX_REQUEST_BYTES + 1) });
  assert.equal(tooLarge.status, 413);
  const chunked = await send(gateway, "/v1/device", ["a".repeat(MAX_REQUEST_BYTES), "b"]);
  assert.equal(chunked.status, 413);
  assert.equal(chunked.headers.connection, "close");
  assert.deepEqual(chunked.body, {error: "invalid_request"});
  assert.equal((await send(gateway, "/v1/revoke", ["{"])).status, 400);
  assert.equal((await send(gateway, "/healthz", ["private"], {}, "GET")).status, 400);
  assert.equal((await send(gateway, "/v1/device", [], {}, "GET")).status, 405);
});
