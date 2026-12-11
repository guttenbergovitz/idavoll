# Idavoll

**Create. Share. Govern.**

Idavoll is an open-source, self-hosted control plane for the software that employees build themselves: scripts, snippets, small tools and AI-assistant prompts. People register what they made, share it with colleagues or teams, and others find it and use it. Governance is there from day one but stays out of the way, and grows with need. It is a library of an organisation's digital work with controlled sharing, not a code host or a hosting platform.

Idavoll is a companion to [Ravner](../ravner). The integration is optional and the two never share a database.

## Status

Phase 1, first vertical slice (see `documentation/roadmap.md`). Not yet suitable for production use.

| Area | State |
|---|---|
| Accounts, teams, sign-in (OpenID Connect) | Working |
| Asset registry: snippets, external URLs, uploaded files, revision history | Working |
| Sharing and marketplace: share with teams, discover, use | Working |
| MCP server for AI assistants: personal access tokens and OAuth 2.1 | Working |
| Governance view: central register, audit history, just-in-time content access | Working |
| Secret redaction and secret detection on save | Working |
| Risk classification, policy evaluation, usage analytics | Planned |
| Backstage exporter, Ravner integration | Planned |

Spec files in `documentation/specifications/` are the source of truth for what each area does and how it was verified.

## Quick start

Prerequisites: [mise](https://mise.jdx.dev) (or asdf) for the toolchain in `.tool-versions`, [Task](https://taskfile.dev), a Docker-compatible runtime (Colima, Docker, Podman) and [bd](https://github.com/gastownhall/beads) for issue tracking.

```sh
mise install
task setup      # Postgres on :5433, deps, DB, assets
task dev        # http://localhost:4000
task db-seed    # sample people, teams and assets (idempotent, development only)
task db-reset   # drop, create, migrate and seed
task precommit  # full quality gate
```

`task --list` shows every command.

Sign in at `/sign-in` with any email address (development only). `admin@idavoll.local` is a governance administrator and can create teams. Production sign-in uses OpenID Connect; see `.env.example` for all settings.

## Using Idavoll from an AI assistant

Idavoll serves MCP at `/mcp`. There are two ways to connect.

- **Personal access token.** Create one at `/tokens` and run the command shown there for Claude Code or Codex.
- **OAuth 2.1.** Assistants register themselves, you consent per client, and access tokens expire after 15 minutes (refresh tokens after 30 days). See spec 0008.

Hosted assistants such as claude.ai must be able to reach `PHX_HOST` from the internet, so exposing the deployment is your decision. Desktop and CLI clients only need loopback access.

## Architecture in brief

- Elixir 1.19 on OTP 28, Phoenix 1.8 with LiveView, PostgreSQL.
- Governance resources (teams, memberships, access tokens, the catalogue) are [Ash](https://ash-hq.org) resources with explicit business actions, policies and an audit trail. The user record and future high-volume paths stay on plain Ecto.
- `Idavoll.Accounts` and `Idavoll.Catalogue` are the stable facades. The web layer and MCP never call the repository directly.
- Audit history is append-only, enforced by database triggers.
- Everything submitted by users is treated as untrusted. Content is escaped, never rendered as HTML, and files are served as attachments.

Decisions and their reasoning are in `documentation/adr/`.

## Documentation

- `documentation/product/charter.md`: the product mandate.
- `documentation/architecture/`: domain model, access and contribution model, threat model.
- `documentation/adr/`: architecture decision records.
- `documentation/specifications/`: feature specifications with acceptance criteria.
- `documentation/roadmap.md`: phase intent. Tracked work lives in beads (`bd ready`).

## Running in production

- **Sign-in:** configure OpenID Connect as described in `.env.example`.
- **OAuth:** set `OAUTH2_SIGNING_SECRET` to at least 32 random bytes, for example `openssl rand -base64 48`. The application refuses to start without it.
- **Reverse proxy:** rate limits key on the connection address, so behind a proxy all clients currently share one limit. Trusted-proxy resolution is planned.
- **Uploaded files** (spec 0010): one file per revision, up to 5 MB, and 25 MB per asset, stored in PostgreSQL. Idavoll never opens or runs a file and serves downloads as attachments with a restrictive CSP. It does **not** scan for malware. If your policy requires it, scan at the network edge or add a hook before the file reaches `Idavoll.Catalogue.ArtifactStorage`.
- **Backups:** file bytes live in the main database, so size the database and backups for them. A redaction (spec 0007) rewrites live data only. Earlier backups still contain the original text, and a leaked credential must still be revoked at its source.
- **Logging:** run at `info` level. Debug query logs can contain request data.

## Contributing

- `mix precommit` (or `task precommit`) must pass: warnings as errors, format check, Credo strict, Sobelow, tests and Dialyzer.
- Commits follow Conventional Commits, for example `feat(catalogue): add file uploads`, on topic branches.
- Every user-visible change adds a line under `## [Unreleased]` in `CHANGELOG.md`.
- Work is tracked in beads, not in markdown lists. Contributor and agent conventions are in `AGENTS.md`.
- Everything in the repository is written in British English.

## Licence

No licence file yet, same as Ravner: all rights reserved until the project owner decides (see `documentation/adr/` and beads).
