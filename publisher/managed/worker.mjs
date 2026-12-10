export const MAX_REQUEST_BYTES = 17 * 1024;
const MAX_RESPONSE_BYTES = 512 * 1024;
const OAUTH = "https://www.pandora.com/oauth/v1";
const CLIENT_ID = /^[A-Za-z0-9_-]{1,128}$/;
const TOKEN = /^[A-Za-z0-9._~+/=-]{1,16384}$/;
const ACTIVATION_HOSTS = new Set(["pandora.com", "www.pandora.com", "pdora.co"]);

function respond(status, body, headers = {}) {
  return Response.json(body, { status, headers: {
    "Cache-Control": "no-store",
    "Referrer-Policy": "no-referrer",
    ...headers,
  } });
}

function error(status, reason, headers) {
  return respond(status, { error: reason }, headers);
}

async function jsonObject(message, maxBytes) {
  if (!message.body) throw new Error("missing body");
  const reader = message.body.getReader();
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let size = 0;
  let json = "";
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > maxBytes) throw new Error("oversized body");
      json += decoder.decode(value, { stream: true });
    }
    const parsed = JSON.parse(json + decoder.decode());
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error("not an object");
    return parsed;
  } catch (cause) {
    await reader.cancel().catch(() => {});
    throw cause;
  } finally {
    reader.releaseLock();
  }
}

function trustedActivationUrl(value) {
  if (typeof value !== "string" || value.length > 8192 || /[\s\\\u0000-\u001f\u007f-\u009f]/u.test(value)) return false;
  try {
    const url = new URL(value);
    return url.protocol === "https:" && ACTIVATION_HOSTS.has(url.hostname) && !url.port && !url.username && !url.password;
  } catch {
    return false;
  }
}

function pairingReply(upstream, id) {
  const { verification_uri, verification_uri_complete, user_code, device_code, expires_in, interval = 5 } = upstream;
  if (!trustedActivationUrl(verification_uri) ||
      typeof user_code !== "string" || !/^[A-Za-z0-9-]{4,16}$/.test(user_code) ||
      typeof device_code !== "string" || !device_code || device_code.length > 8192 ||
      !Number.isSafeInteger(expires_in) || !Number.isSafeInteger(interval) ||
      interval < 1 || expires_in < interval || expires_in > 1800) {
    throw new Error("invalid pairing reply");
  }
  const body = { client_id: id, verification_uri, user_code, device_code, expires_in, interval };
  if (trustedActivationUrl(verification_uri_complete)) body.verification_uri_complete = verification_uri_complete;
  return body;
}

function renewalReply(upstream, previousToken) {
  const access_token = upstream.access_token ?? upstream.authToken;
  const refresh_token = upstream.refresh_token ?? previousToken;
  const { expires_in, token_type } = upstream;
  if (typeof access_token !== "string" || !TOKEN.test(access_token) ||
      typeof refresh_token !== "string" || !TOKEN.test(refresh_token) ||
      typeof token_type !== "string" || token_type.toLowerCase() !== "bearer" ||
      !Number.isSafeInteger(expires_in) || expires_in < 1) {
    throw new Error("invalid renewal reply");
  }
  return { access_token, refresh_token, expires_in, token_type: "Bearer" };
}

async function callPandora(path, id, secret, values, fetchImpl) {
  const credentials = new TextEncoder().encode(`${id}:${secret}`);
  return fetchImpl(`${OAUTH}/${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded",
      Authorization: `Basic ${btoa(String.fromCharCode(...credentials))}` },
    body: new URLSearchParams(values),
    redirect: "error",
    signal: AbortSignal.timeout(8000),
  });
}

export function configured(env) {
  const id = env.MICRO_PANDORA_APP_ID;
  const secret = env.MICRO_PANDORA_APP_SECRET;
  return typeof id === "string" && CLIENT_ID.test(id) && typeof secret === "string" &&
    secret.length > 0 && secret.length <= 4096;
}

export async function handle(request, env, fetchImpl = fetch) {
  const url = new URL(request.url);
  const { pathname, search } = url;
  const id = env.MICRO_PANDORA_APP_ID;
  const secret = env.MICRO_PANDORA_APP_SECRET;
  const ready = configured(env);

  if (pathname === "/" || pathname === "/healthz") {
    if (request.method !== "GET") return error(405, "method_not_allowed", { Allow: "GET" });
    return ready ? respond(200, { status: "ready" }) : error(503, "sign_in_unavailable");
  }
  if (!["/v1/device", "/v1/refresh", "/v1/revoke"].includes(pathname)) return error(404, "not_found");
  if (request.method !== "POST") return error(405, "method_not_allowed", { Allow: "POST" });
  if (!ready) return error(503, "sign_in_unavailable");

  const isJson = request.headers.get("Content-Type")?.split(";", 1)[0].trim().toLowerCase() === "application/json";
  if (search || !isJson) return error(400, "invalid_request");
  let data;
  try {
    data = await jsonObject(request, MAX_REQUEST_BYTES);
  } catch {
    return error(400, "invalid_request");
  }
  try {
    if (pathname === "/v1/device") {
      if (Object.keys(data).length) return error(400, "invalid_request");
      const upstream = await callPandora("device", id, secret, { scope: "webapi" }, fetchImpl);
      if (upstream.status !== 200) {
        await upstream.body?.cancel();
        return error(503, "pairing_unavailable");
      }
      return respond(200, pairingReply(await jsonObject(upstream, MAX_RESPONSE_BYTES), id));
    }

    const token = data.refresh_token;
    if (Object.keys(data).length !== 1 || typeof token !== "string" || !TOKEN.test(token)) {
      return error(400, "invalid_request");
    }
    if (pathname === "/v1/revoke") {
      const upstream = await callPandora("revoke", id, secret, { token }, fetchImpl);
      await upstream.body?.cancel();
      return upstream.status === 200 ? respond(200, { signed_out: true }) : error(503, "sign_out_unavailable");
    }
    const upstream = await callPandora("token", id, secret, { grant_type: "refresh_token", refresh_token: token }, fetchImpl);
    if (upstream.status !== 200) {
      await upstream.body?.cancel();
      if ([400, 401, 403].includes(upstream.status)) return error(401, "renewal_declined");
      return error(503, "renewal_unavailable");
    }
    return respond(200, renewalReply(await jsonObject(upstream, MAX_RESPONSE_BYTES), token));
  } catch {
    return error(502, "pandora_unavailable");
  }
}

export default {
  fetch(request, env) {
    return handle(request, env);
  },
};
