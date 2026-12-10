FROM node:26-bookworm-slim

WORKDIR /app
COPY publisher/managed/worker.mjs ./managed/
COPY publisher/server.mjs ./
USER node
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=4s --start-period=10s \
  CMD ["node", "-e", "fetch('http://127.0.0.1:8080/healthz',{signal:AbortSignal.timeout(3000)}).then(r=>process.exit(r.ok?0:1),()=>process.exit(1))"]
CMD ["node", "server.mjs"]
