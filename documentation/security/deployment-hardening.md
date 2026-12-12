# Deployment hardening notes

What the application assumes about the environment it runs in. Written for the review 0001 findings; extend it as deployment documentation grows.

## Reverse proxy and TLS (F13)

- Idavoll redirects every plain HTTP request to HTTPS and sends HSTS. It believes `X-Forwarded-Proto` to know whether the original request was HTTPS (`force_ssl: [rewrite_on: [:x_forwarded_proto]]`).
- Therefore the reverse proxy must set `X-Forwarded-Proto` itself, replacing any value sent by the client, and the application port must not be reachable except through the proxy. A client that can reach the port directly can claim `https`.
- Health checks go through HTTPS too. If a health check must use HTTP, add its path to `exclude: [paths: [...]]` in `config/prod.exs` rather than excluding a host.

## Client addresses and rate limits

- Rate limits use the client address. Behind a reverse proxy, set `TRUSTED_PROXIES` to the proxy addresses or CIDR ranges (comma separated, for example `10.0.0.0/8,fd00::/8`). Idavoll then reads the client from `X-Forwarded-For`, from right to left, and only while each hop comes from a trusted proxy. The proxy must append the address it saw to `X-Forwarded-For` rather than pass on what the client sent unchecked. An unreadable entry stops the application at boot.
- Without `TRUSTED_PROXIES`, `X-Forwarded-For` is ignored and every visitor behind the proxy shares one budget.

## Sign-in configuration (F3)

- `OIDC_ALLOWED_DOMAINS` lists the email domains that may sign in (comma separated).
- `OIDC_AUTO_PROVISION=true` creates an account on first sign-in. Production refuses to start with it on and no allowlist.
- `OIDC_TRUST_EMAIL=true` only for providers that issue organisation-managed emails and omit `email_verified`.
- Set `OIDC_ISSUER` when running the migration of 2026-12-11, so existing users get their issuer recorded. Otherwise it is recorded at their next sign-in.

## Sessions (F6)

- A session lasts 14 days at most and ends after 12 hours without use. Expired and idle sessions are deleted when anyone signs in.
