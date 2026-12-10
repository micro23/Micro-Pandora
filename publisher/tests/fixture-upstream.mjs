import assert from "node:assert/strict";
import { startGateway } from "../server.mjs";

async function simulatedPandora(url, options) {
  assert.equal(options.headers.Authorization, "Basic " + btoa("fixture-app:fixture-only"));
  const values = Object.fromEntries(options.body);
  switch (url) {
    case "https://www.pandora.com/oauth/v1/device":
      assert.deepEqual(values, { scope: "webapi" });
      return Response.json({
        verification_uri: "https://www.pandora.com/activate",
        verification_uri_complete: "https://www.pandora.com/activate?code=TEST1234",
        user_code: "TEST1234", device_code: "fixture-device", expires_in: 60, interval: 5,
      });
    case "https://www.pandora.com/oauth/v1/token":
      assert.deepEqual(values, { grant_type: "refresh_token", refresh_token: "paired.refresh" });
      return Response.json({
        token_type: "Bearer", access_token: "restored.access", refresh_token: "restored.refresh", expires_in: 60,
      });
    case "https://www.pandora.com/oauth/v1/revoke":
      assert.deepEqual(values, { token: "restored.refresh" });
      return Response.json({});
    default:
      throw new Error("Unexpected fixture request.");
  }
}

startGateway(process.env, simulatedPandora);
