# Idavoll

**Create. Share. Govern.**

Idavoll is a self-hosted catalogue for the small pieces of software that employees build for themselves: a script that cleans a monthly report, a spreadsheet macro, a prompt that works well with an AI assistant. It is open source.

## Why it exists

Most organisations are full of useful little tools that live on one person's laptop. Colleagues do the same job by hand because they do not know the tool exists. IT and security cannot see what is out there, who depends on it, or whether it handles anything sensitive. When the author leaves, the tool goes with them.

Idavoll gives these tools a shared home without turning the author into a software vendor:

- **The author** registers a tool in a minute: a pasted snippet, a link, or a file. Nothing else is required.
- **Colleagues** find it, read what it is for, and get what they need to use it, including from an AI assistant.
- **Governance** gets a central register, a history of changes with who made them, and a way to look into private content only with a recorded reason and a short time limit.

The aim is to make the sensible path the easy one, so people share things in the open instead of hiding them. Rules and controls are added gradually, and only where they pay for themselves.

## What it does today

- **Share** snippets, external links, uploaded files (up to 5 MB), skills and agents (zip, checked on upload) and connectors, with a summary, usage notes, a category, tags and a full revision history.
- **Guide** colleagues with "How to use it" steps for the platform the asset was made on, with the vendor source and the date the steps were checked.
- **Share** with chosen teams, and browse or search what others have shared. Owners see how often their asset was opened, copied or downloaded (counts only, never who).
- **Use from an AI assistant** through MCP: Claude Code and Codex connect with a personal token, and clients that speak OAuth 2.1 can register themselves (not yet tested against a hosted assistant).
- **Catch mistakes:** warns before saving text that looks like a password or API key, and can remove a leaked secret from every revision afterwards.
- **Oversee:** governance administrators see every asset, who owns it and how it changed. Reading content needs a stated reason, expires after 15 minutes and can be ended early, and every read is logged. Administrators also manage teams, the platform allow-list and categories.

Not built yet: risk classification, policy checks, usage analytics beyond per-asset counts, a Backstage exporter and the Ravner integration (its contracts are checked, see `documentation/architecture/ravner-integration-contracts.md`). Idavoll is in Phase 1 (see `documentation/roadmap.md`) and is not ready for production use. Each feature has a specification in `documentation/specifications/` that says what was built and how it was verified.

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

Hosted assistants such as claude.ai must be able to reach `PHX_HOST` from the internet, so exposing the deployment is your decision. Desktop and CLI clients only need to reach Idavoll from the machine they run on. Details and the tool reference: [`documentation/guides/mcp.md`](documentation/guides/mcp.md).

## Architecture in brief

- Elixir 1.19 on OTP 28, Phoenix 1.8 with LiveView, PostgreSQL.
- Governance resources (teams, memberships, access tokens, the catalogue) are [Ash](https://ash-hq.org) resources with explicit business actions, policies and an audit trail. The user record and future high-volume paths stay on plain Ecto.
- `Idavoll.Accounts` and `Idavoll.Catalogue` are the stable facades. The web layer and MCP never call the repository directly.
- Audit history is append-only, enforced by database triggers.
- Everything submitted by users is treated as untrusted. Content is escaped, never rendered as HTML, and files are served as attachments.

Decisions and their reasoning are in `documentation/adr/`.

## Documentation

| If you want to | Read |
| --- | --- |
| Share and find things colleagues made | [User guide](documentation/guides/user-guide.md) |
| Connect an AI assistant, or see every MCP tool | [MCP guide](documentation/guides/mcp.md) |
| Run governance: teams, platforms, categories, content access, redaction, audit | [Administrator guide](documentation/guides/administrator-guide.md) |
| Install, upgrade and back up | [Deployment](documentation/operations/deployment.md) and [deployment hardening](documentation/security/deployment-hardening.md) |
| Look up an environment variable | [Configuration reference](documentation/operations/configuration.md) |
| Work on the code | [Development guide](documentation/development.md) and `AGENTS.md` |
| Understand why it is built this way | [Charter](documentation/product/charter.md), [ADRs](documentation/adr/), [architecture](documentation/architecture/) |
| Check what a feature does and how it was verified | [Specifications](documentation/specifications/) |
| See what comes next | [Roadmap](documentation/roadmap.md). Tracked work lives in beads (`bd ready`). |

The full index is [`documentation/README.md`](documentation/README.md).

## Running in production

Build the container image with `task image` and run it with `compose.prod.yml`: see [`documentation/operations/deployment.md`](documentation/operations/deployment.md). Every setting is listed in [`documentation/operations/configuration.md`](documentation/operations/configuration.md).

- **Sign-in:** configure OpenID Connect. The first governance administrators come from `IDAVOLL_BOOTSTRAP_ADMINS`, which only applies to accounts created after it is set.
- **OAuth:** set `OAUTH2_SIGNING_SECRET` to at least 32 random bytes, for example `openssl rand -base64 48`. The application refuses to start without it.
- **Reverse proxy:** set `TRUSTED_PROXIES` to the proxy's address, so rate limits see each client rather than the proxy (see `documentation/security/deployment-hardening.md`).
- **Uploaded files** (spec 0010): one file per revision, up to 5 MB, and 25 MB per asset, stored in PostgreSQL. Idavoll never opens or runs a file and serves downloads as attachments with a restrictive CSP. It does **not** scan for malware. If your policy requires it, scan at the network edge or add a hook before the file reaches `Idavoll.Catalogue.ArtifactStorage`.
- **Backups:** file bytes live in the main database, so size the database and backups for them. A redaction (spec 0007) rewrites live data only. Earlier backups still contain the original text, and a leaked credential must still be revoked at its source.
- **Logging:** run at `info` level. Debug query logs can contain request data.

## Contributing

- `mix precommit` (or `task precommit`) must pass: warnings as errors, format check, Credo strict, Sobelow, tests and Dialyzer.
- Commits follow Conventional Commits, for example `feat(catalogue): add file uploads`, on topic branches.
- Every user-visible change adds a line under `## [Unreleased]` in `CHANGELOG.md`.
- Work is tracked in beads, not in markdown lists. The workflow, code layout and release steps are in [`documentation/development.md`](documentation/development.md); agent conventions are in `AGENTS.md`.
- Everything in the repository is written in British English.

## Licence

MIT, see [`LICENSE`](LICENSE). Copyright (c) 2026 Krzysztof Krzyś. The decision is recorded in [ADR 0013](documentation/adr/0013-mit-licence.md).
