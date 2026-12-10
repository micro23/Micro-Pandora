import { createServer } from "node:http";
import { configured, handle, MAX_REQUEST_BYTES } from "./managed/worker.mjs";

const errorHeaders = {
  "content-type": "application/json",
  "cache-control": "no-store",
  "referrer-policy": "no-referrer",
  "connection": "close",
};

export function createGateway(env, fetchImpl = fetch) {
  if (!configured(env)) throw new Error("Configure an approved Pandora application ID and secret.");
  const server = createServer({
    maxHeaderSize: 16 * 1024,
    headersTimeout: 10_000,
    requestTimeout: 15_000,
    connectionsCheckingInterval: 1_000,
    keepAliveTimeout: 5_000,
  }, async (incoming, outgoing) => {
    const reject = (status) => {
      incoming.resume();
      outgoing.writeHead(status, errorHeaders).end('{"error":"invalid_request"}');
    };
    try {
      if (!incoming.url.startsWith("/")) return reject(400);
      if (Number(incoming.headers["content-length"]) > MAX_REQUEST_BYTES) return reject(413);
      const chunks = [];
      let size = 0;
      for await (const chunk of incoming.iterator({ destroyOnReturn: false })) {
        size += chunk.length;
        if (size > MAX_REQUEST_BYTES) return reject(413);
        chunks.push(chunk);
      }
      if (size && (incoming.method === "GET" || incoming.method === "HEAD")) return reject(400);
      const request = new Request("http://localhost" + incoming.url, {
        method: incoming.method,
        headers: { "content-type": incoming.headers["content-type"] || "" },
        body: size ? Buffer.concat(chunks, size) : undefined,
      });
      const response = await handle(request, env, fetchImpl);
      outgoing.writeHead(response.status, Object.fromEntries(response.headers));
      outgoing.end(Buffer.from(await response.arrayBuffer()));
    } catch {
      if (!outgoing.headersSent && !outgoing.destroyed) reject(400);
      else outgoing.destroy();
    }
  });
  server.maxRequestsPerSocket = 100;
  server.maxConnections = 32;
  return server;
}

export function startGateway(env, fetchImpl = fetch) {
  const server = createGateway(env, fetchImpl);
  const stop = () => {
    const deadline = setTimeout(() => server.closeAllConnections(), 10_000).unref();
    server.close(() => clearTimeout(deadline));
  };
  process.once("SIGTERM", stop);
  process.once("SIGINT", stop);
  server.listen(8080, "0.0.0.0");
}

if (import.meta.main) startGateway(process.env);
