# Idavoll

**Create. Share. Govern.** An open-source, self-hosted control plane for registering, sharing and governing employee-developed (citizen) software. Companion to [Ravner](../ravner). Status: Phase 0, foundations only. See `documentation/product/charter.md` and `documentation/roadmap.md`.

## Quick start

Prerequisites: [mise](https://mise.jdx.dev) (or asdf) for the toolchain in `.tool-versions`, [Task](https://taskfile.dev), Docker-compatible runtime (Colima, Docker, Podman), [bd](https://github.com/gastownhall/beads).

```sh
mise install
task setup      # Postgres on :5433, deps, DB, assets
task dev        # http://localhost:4000
task precommit  # full quality gate
```

Sign in at `/sign-in` with any email (development only). `admin@idavoll.local` is a governance administrator and can create teams. Production sign-in uses OpenID Connect, see `.env.example`.

To use Idavoll from an AI assistant (Claude Code, Codex), create a token under your name in the header (`/tokens`) and run the command shown there.

`task --list` shows all commands. Contributor and agent conventions are in `AGENTS.md`.

## Licence

No licence file yet, same as Ravner: all rights reserved until the project owner decides (see `documentation/adr/` and beads).
