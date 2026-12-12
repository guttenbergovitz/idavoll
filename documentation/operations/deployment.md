# Deploying Idavoll

How to run Idavoll from its container image on one host (beads idavoll-ahp, idavoll-jnj). Read `documentation/security/deployment-hardening.md` as well.

## What you need

- A host with Docker (or a compatible runtime) and Docker Compose.
- A reverse proxy with TLS in front of Idavoll (for example Caddy, nginx or Traefik). Idavoll redirects every plain HTTP request to HTTPS, including requests for `localhost`.
- An OpenID Connect identity provider and a client registered for Idavoll, with the redirect URI `https://<your host>/auth/oidc/callback`. Production has no other way to sign in.

## Build

```sh
task image          # builds idavoll:<version> and writes the SBOM to _build/sbom/
```

The image is a Phoenix release on Debian slim: no Mix, compilers or source code, runs as `nobody`, with `tini` as init. Base image versions are pinned in `Dockerfile` and follow `.tool-versions`.

## Configure

```sh
cp .env.prod.example .env.prod
```

Fill in every value. `POSTGRES_PASSWORD` goes into a database URL, so use letters and digits (`openssl rand -hex 24`). `SECRET_KEY_BASE` and `OAUTH2_SIGNING_SECRET` take `openssl rand -base64 48`. `.env.prod` and `.env.stage` are ignored by git; never commit them.

## Run

```sh
docker compose -f compose.prod.yml --env-file .env.prod up -d --build
```

The `app` service runs the database migrations, then starts the server. Migrations are idempotent, so this is safe on every start. The port is published on `127.0.0.1:4000` only, so only the reverse proxy on the same host reaches it. Point the proxy at it and set `TRUSTED_PROXIES` to the address the proxy connects from, so rate limits see each client.

A staging instance on the same host uses its own project name, env file and port:

```sh
IDAVOLL_ENV_FILE=.env.stage IDAVOLL_PORT=4001 \
  docker compose -p idavoll-stage -f compose.prod.yml --env-file .env.stage up -d --build
```

## Upgrade

Pull or check out the new version, then run the same `up -d --build` command. The migrations run before the new version starts. Read the release notes in `CHANGELOG.md` first: some versions change defaults (for example 0.8.0 turned automatic account creation off).

## Back up

All data, including uploaded files, is in PostgreSQL. Back up the `db_data` volume or run `pg_dump`:

```sh
docker compose -f compose.prod.yml --env-file .env.prod exec db pg_dump -U idavoll idavoll > idavoll.sql
```

## SBOM

`task image` writes `_build/sbom/sbom.spdx.json` (SPDX, made by BuildKit's scanner). It lists the Debian packages of the image. It does **not** list the Hex packages: the scanner does not recognise them inside a release, and scanning the build stage did not find them either (checked 2026-12-12). The Hex packages and their exact versions are in `mix.lock`; check them for advisories with `task audit`.

ponytail: no Hex SBOM. The `sbom` Hex package would produce a CycloneDX file, but version 0.12.1 pins `hex_core` below 0.22.0 and so pulls in two high-severity advisories (EEF-CVE-2026-141137, EEF-CVE-2026-141265). Upgrade path: add it once a release allows `hex_core` 0.22, tracked in beads.

## Not covered yet

- Health check endpoint (the image has no HTTP client; check the TCP port or the proxy).
- Running more than one application node (rate limits and caches are per node).
- Publishing images to a registry.
