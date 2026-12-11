# Deployment hardening notes

What the application assumes about the environment it runs in. Written for the review 0001 findings; extend it as deployment documentation grows.

## Reverse proxy and TLS (F13)

- Idavoll redirects every plain HTTP request to HTTPS and sends HSTS. It believes `X-Forwarded-Proto` to know whether the original request was HTTPS (`force_ssl: [rewrite_on: [:x_forwarded_proto]]`).
- Therefore the reverse proxy must set `X-Forwarded-Proto` itself, replacing any value sent by the client, and the application port must not be reachable except through the proxy. A client that can reach the port directly can claim `https`.
- Health checks go through HTTPS too. If a health check must use HTTP, add its path to `exclude: [paths: [...]]` in `config/prod.exs` rather than excluding a host.

## Client addresses and rate limits

- Rate limits use the address of the TCP peer. Behind a proxy that is the proxy, so every visitor shares one budget. Trusted proxy address handling is tracked in bead idavoll-2be.32.

## Sign-in configuration (F3)

- `OIDC_ALLOWED_DOMAINS` lists the email domains that may sign in (comma separated).
- `OIDC_AUTO_PROVISION=true` creates an account on first sign-in. Production refuses to start with it on and no allowlist.
- `OIDC_TRUST_EMAIL=true` only for providers that issue organisation-managed emails and omit `email_verified`.
- Set `OIDC_ISSUER` when running the migration of 2026-12-11, so existing users get their issuer recorded. Otherwise it is recorded at their next sign-in.

## Sessions (F6)

- A session lasts 14 days at most and ends after 12 hours without use. Expired and idle sessions are deleted when anyone signs in.
