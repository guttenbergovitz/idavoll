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

`task --list` shows all commands. Contributor and agent conventions are in `AGENTS.md`.

## License

No license file yet, same as Ravner: all rights reserved until the project owner decides (see `documentation/adr/` and beads).
