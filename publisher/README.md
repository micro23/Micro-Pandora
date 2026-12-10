# Micro-Pandora sign-in service

This service handles the Pandora OAuth requests that require the application secret. Micro-Pandora opens Pandora’s sign-in page and plays audio from Pandora directly. Listeners install the Omarchy plugin normally. This optional service is operated by the publisher and requires an approved Pandora application. The stock release uses Pandora web or Pithos. [Player sign-in guide](../docs/native-sign-in.md)

A publisher-configured build uses one shared HTTPS origin. The project maintainer configures the sign-in service once. A hosted Worker and the Docker image run the same sign-in handler for device authorization, refresh, and revocation. Docker serves it with Node’s built-in HTTP server on the official Node LTS image. Its runtime secrets are `MICRO_PANDORA_APP_ID` and `MICRO_PANDORA_APP_SECRET`. From the `publisher` directory, run `node --test managed/worker.test.mjs tests/server.test.mjs` with Node LTS to check both deployments. The container runs as the unprivileged `node` user, bounds incoming requests to 17 KiB, and keeps request bodies and tokens out of logs. [Shared sign-in handler](managed/worker.mjs) · [Container entry point](server.mjs)

## Run with HTTPS on a Docker host

An approved Pandora application supplies the application ID and secret. Set `MICRO_PANDORA_APP_ID` and `MICRO_PANDORA_APP_SECRET` as runtime secrets on the host. The service exits at startup if either is missing or malformed. [Pandora application setup](https://developer.pandora.com/docs/key-concepts/applications/)

Point a public hostname at the Docker host and allow inbound ports 80 and 443. Export `MICRO_PANDORA_HOST` as the hostname without a scheme or path, and set `MICRO_PANDORA_ACME_EMAIL` to the contact address for certificate renewal. With the four variables set, run from this directory:

```bash
docker compose up --build -d
```

Traefik obtains and renews the certificate, redirects HTTP to HTTPS, and rate-limits device-code requests by connecting IP. The gateway container stays on the Compose network.

## Run behind an existing HTTPS ingress

For a Docker host with a local HTTPS proxy, forward requests to `127.0.0.1:8080`. Export the application ID and secret before running:

```bash
docker build -f Dockerfile -t micro-pandora-sign-in ..
docker run --rm --name micro-pandora-sign-in \
  --read-only --tmpfs /tmp \
  --publish 127.0.0.1:8080:8080 \
  --env MICRO_PANDORA_APP_ID --env MICRO_PANDORA_APP_SECRET \
  micro-pandora-sign-in
```

For a managed container host, use internal port `8080`, inject both values with the host’s secret settings, and route a public HTTPS hostname to the container. Configure the ingress to rate-limit `POST /v1/device` per client and keep request and response bodies out of logs. Renewal and revocation requests carry refresh tokens.

## Verify the public endpoint

```bash
curl --fail --silent --show-error https://YOUR_SIGN_IN_HOST/healthz
```

`{"status":"ready"}` confirms that the service loaded its runtime configuration. Use the [native player guide](../docs/native-sign-in.md) to pair a listener, play a station, restart the player, and sign out. That exercise verifies the application’s access to Pandora.
