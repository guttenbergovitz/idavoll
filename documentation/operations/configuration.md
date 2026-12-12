# Configuration reference

Every setting Idavoll reads from the environment, taken from `config/runtime.exs`, `config/dev.exs`, `config/test.exs` and `compose.prod.yml`. There are no other runtime settings. Templates: `.env.example` (development) and `.env.prod.example` (production, see `deployment.md`).

Idavoll reads these values once, when it starts. Restart it after a change.

## Required in production

The release refuses to start if any of these is missing.

| Variable | What it is | How to make it |
| --- | --- | --- |
| `DATABASE_URL` | PostgreSQL connection, `ecto://USER:PASS@HOST/DATABASE`. `compose.prod.yml` builds it from `POSTGRES_PASSWORD`. | Use letters and digits in the password: `openssl rand -hex 24` |
| `SECRET_KEY_BASE` | Signs and encrypts cookies. Also the key for the redaction fingerprint (spec 0007), so changing it changes new fingerprints. | `openssl rand -base64 48` |
| `OAUTH2_SIGNING_SECRET` | Signs OAuth access tokens for MCP clients (ADR 0011). At least 32 bytes. Changing it invalidates every issued OAuth token. | `openssl rand -base64 48` |
| `PHX_HOST` | The public host name, as people type it. Used in links, the OAuth issuer and the MCP address shown at `/tokens`. Defaults to `example.com`, which is never what you want. | Your host name |

The release also needs `PHX_SERVER=true` to serve HTTP. The container image sets it.

## Sign-in (OpenID Connect)

Production has no other sign-in method (ADR 0003). OIDC is on when `OIDC_ISSUER` is set. Register the redirect URI `https://<PHX_HOST>/auth/oidc/callback` at your identity provider.

| Variable | Default | Meaning |
| --- | --- | --- |
| `OIDC_ISSUER` | unset (OIDC off) | Issuer URL of the identity provider. Discovery is read from it. |
| `OIDC_CLIENT_ID` | required with the issuer | Client ID registered for Idavoll. |
| `OIDC_CLIENT_SECRET` | required with the issuer | Client secret. |
| `OIDC_PROVIDER_LABEL` | `single sign-on` | Text on the sign-in button. |
| `OIDC_ALLOWED_DOMAINS` | empty (any domain) | Comma-separated email domains allowed to sign in, compared in lower case. |
| `OIDC_AUTO_PROVISION` | `false` | `true` creates an account on first sign-in. With `false`, only people who already have an account can sign in. Production refuses `true` with an empty `OIDC_ALLOWED_DOMAINS`. |
| `OIDC_TRUST_EMAIL` | `false` | `true` accepts the email claim without `email_verified`. Only for providers that issue organisation-managed addresses and omit the claim, such as Microsoft Entra ID. Security review 0001, F1. |

## People and roles

| Variable | Default | Meaning |
| --- | --- | --- |
| `IDAVOLL_BOOTSTRAP_ADMINS` | empty | Comma-separated emails that get the governance administrator role. The role is given when the account is **created**, so list the address before that person first signs in. An existing account is not promoted. |

In development, `admin@idavoll.local` is a bootstrap administrator (`config/dev.exs`).

## Network

| Variable | Default | Meaning |
| --- | --- | --- |
| `PORT` | `4000` | HTTP port inside the container or on the host. |
| `TRUSTED_PROXIES` | empty | Comma-separated addresses or CIDR ranges of reverse proxies whose `X-Forwarded-For` is believed. Leave empty when clients connect directly. With a proxy and an empty value, every client shares the proxy's rate limits. An unreadable entry stops the boot. See `documentation/security/deployment-hardening.md`. |
| `ECTO_IPV6` | `false` | `true` connects to PostgreSQL over IPv6. |
| `POOL_SIZE` | `10` | Database connections per node. |
| `DNS_CLUSTER_QUERY` | unset | DNS name for clustering several nodes. Idavoll is documented for one node: rate limits are per node (see `Idavoll.RateLimiter`). |

Production always redirects HTTP to HTTPS and sends HSTS, including for `localhost`. Put a TLS-terminating proxy in front, and have it send `X-Forwarded-Proto: https`, or every request loops back to the redirect.

## Container and Compose

Read by `compose.prod.yml`, not by Idavoll.

| Variable | Default | Meaning |
| --- | --- | --- |
| `POSTGRES_PASSWORD` | required | Password of the `idavoll` database user, used by both containers. |
| `IDAVOLL_VERSION` | `latest` | Image tag to run. |
| `IDAVOLL_ENV_FILE` | `.env.prod` | Env file for the app container, for example `.env.stage`. |
| `IDAVOLL_PORT` | `4000` | Host port, published on `127.0.0.1` only. |

## Development and test

| Variable | Default | Meaning |
| --- | --- | --- |
| `IDAVOLL_DB_PORT` | `5433` | Host port of the local PostgreSQL container (`task compose-up`). |
| `MIX_TEST_PARTITION` | unset | Suffix for the test database when tests run in partitions. |

The development sign-in form at `/sign-in` accepts any email address. It is switched on in `config/dev.exs` and `config/test.exs` only, and the application refuses to start in production if it is on.

## Fixed limits

These are constants in the code, not settings. Change them in code and in the matching database constraint.

| Limit | Value | Where |
| --- | --- | --- |
| Uploaded file | 5 MB per revision, 25 MB per asset | spec 0010 |
| Tags | 10 per asset | spec 0014 |
| Governance content grant | 15 minutes | ADR 0010 |
| OAuth access and refresh tokens | 15 minutes and 30 days | spec 0008 |
| Rate limits | per client and per minute, per node | `Idavoll.RateLimiter` and its callers |
