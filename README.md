# Idavoll

**Create. Share. Govern.** An open-source, self-hosted control plane for registering, sharing and governing employee-developed (citizen) software. Companion to [Ravner](../ravner). Status: Phase 0, foundations only. See `documentation/product/charter.md` and `documentation/roadmap.md`.

## Quick start

Prerequisites: [mise](https://mise.jdx.dev) (or asdf) for the toolchain in `.tool-versions`, [Task](https://taskfile.dev), Docker-compatible runtime (Colima, Docker, Podman), [bd](https://github.com/gastownhall/beads).

```sh
mise install
task setup      # Postgres on :5433, deps, DB, assets
task dev        # http://localhost:4000
task precommit  # full quality gate
task db-seed    # sample people, teams and assets (idempotent, dev only)
task db-reset   # drop, create, migrate and seed
```

Sign in at `/sign-in` with any email (development only). `admin@idavoll.local` is a governance administrator and can create teams. Production sign-in uses OpenID Connect, see `.env.example`.

To use Idavoll from an AI assistant (Claude Code, Codex), create a token under your name in the header (`/tokens`) and run the command shown there.

`task --list` shows all commands. Contributor and agent conventions are in `AGENTS.md`.

## Connecting assistants over OAuth

Idavoll is an OAuth 2.1 authorisation server for `/mcp` (spec 0008): assistants register themselves, the person consents, and tokens expire after 15 minutes (refresh tokens after 30 days). Production needs `OAUTH2_SIGNING_SECRET` (at least 32 random bytes, for example `openssl rand -base64 48`); the application refuses to boot without it. Hosted assistants such as claude.ai must reach `PHX_HOST` from the internet, so exposing the deployment is your decision; desktop and CLI clients only need loopback access. Rate limits use the connection address, so behind a reverse proxy all clients share one limit until trusted-proxy resolution exists (the same caveat applies to the MCP limiter). Personal access tokens keep working.

## Licence

No licence file yet, same as Ravner: all rights reserved until the project owner decides (see `documentation/adr/` and beads).
