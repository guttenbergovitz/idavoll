# Developing Idavoll

For contributors. The rules for coding agents, which also apply to people, are in `AGENTS.md`.

## Set-up

You need [mise](https://mise.jdx.dev) or asdf for the toolchain pinned in `.tool-versions` (Elixir 1.19, OTP 28), [Task](https://taskfile.dev), a Docker-compatible runtime for PostgreSQL, and [bd](https://github.com/gastownhall/beads) for issues.

```sh
mise install
task setup      # PostgreSQL on host port 5433, deps, database, assets
task dev        # PostgreSQL and the Phoenix server on http://localhost:4000
task db-seed    # sample people, teams and assets (idempotent)
```

Sign in at `/sign-in` with any address. `admin@idavoll.local` is a governance administrator. A different database port: `IDAVOLL_DB_PORT=5434 task dev`.

In development, Tidewave's MCP server runs at `/tidewave/mcp`, and the mailbox preview is not used (Idavoll sends no email).

## Tasks

`task --list` shows them all. The ones used daily:

| Task | What it does |
| --- | --- |
| `task dev` | PostgreSQL and the dev server |
| `task test` | the ExUnit suite (needs PostgreSQL) |
| `task precommit` | the full gate, see below |
| `task db-reset` | drop, create, migrate and seed |
| `task db-gen-migration -- name` | new migration with the right timestamp |
| `task audit` | Hex and dependency advisories |
| `task image` | release image and its SBOM |

## The quality gate

`mix precommit` (same as `task precommit`) must exit 0 before a change is merged. It runs, in order: compile with warnings as errors (the `boundary` checks are part of the compile), unused-dependency check, format check, `credo --strict`, `sobelow`, the tests, Dialyzer and `mix hex.audit`.

Check the exit code, not the last line. Mix runs the later steps after a failing test, so the output can end with Dialyzer's "done (passed successfully)" while the gate has failed.

## Code layout

| Path | What lives there |
| --- | --- |
| `lib/idavoll/accounts.ex`, `lib/idavoll/accounts/` | Facade and resources for users, teams, memberships, access tokens, OIDC and the OAuth server |
| `lib/idavoll/catalogue.ex`, `lib/idavoll/catalogue/` | Facade and resources for assets, revisions, artifacts, shares, access methods, prerequisites, platforms, categories, governance access and redaction |
| `lib/idavoll/usage.ex`, `lib/idavoll/usage/` | Per-asset daily counters, plain Ecto (spec 0013) |
| `lib/idavoll/mcp/` | The MCP tool surface over the facades (spec 0004) |
| `lib/idavoll/audit/` | Paper-trail mixins: actor and channel on every version |
| `lib/idavoll_web/` | Router, LiveViews, controllers, components and plugs |
| `priv/repo/migrations/` | Migrations, including the database constraints and append-only triggers |
| `documentation/` | Product, architecture, ADRs, specs, operations, guides (index in `documentation/README.md`) |

## Rules that the build enforces

- **Layers.** The `boundary` compiler fails the build when `IdavollWeb` calls `Idavoll.Repo`, or when the core calls `IdavollWeb`. The exception: the core may read the endpoint's configuration. `Idavoll.Application` starts both layers and sits above them. After pulling the change that introduced boundary, run `mix compile --force` once.
- **Ash.** Governance data is Ash resources with named business actions (`register`, `share_with_teams`, `retire`), policies, an actor on every call and a paper trail (ADR 0006). The web layer and MCP go through `Idavoll.Accounts` and `Idavoll.Catalogue`.
- **Constraints in two places.** Limits from `documentation/architecture/domain-model.md` are Ash validations and database constraints.
- **Append-only history.** Version tables reject updates and deletes by trigger. Redaction is the one documented exception (spec 0007).

## Tests

- Tests mirror the code: `test/idavoll/` for the core, `test/idavoll_web/` for LiveViews, controllers and MCP.
- LiveView tests select elements by DOM id and assert on outcomes, not on raw HTML.
- A failing test: `mix test path/to/file_test.exs:LINE`, then `mix test --failed`.
- Security behaviour has regression tests listed in `documentation/architecture/threat-model.md`. A change that touches one of those areas keeps or extends its test.

## Changing things

1. Pick or create a bead (`bd ready`, `bd update <id> --claim`). No markdown to-do lists.
2. Branch `feature/<slug>`, `fix/<slug>`, `chore/<slug>` or `docs/<slug>` from `develop`.
3. A decision that changes the charter or an earlier ADR needs a new ADR. A feature with acceptance criteria gets a spec in `documentation/specifications/`.
4. Add a line under `## [Unreleased]` in `CHANGELOG.md` for anything a user or operator would notice.
5. Commit with Conventional Commits (`feat(catalogue): …`), run `mix precommit`, merge into `develop`.
6. Close the bead with what was done and how it was checked.

Dependencies are added only for a documented need. Prefer the standard library, then an existing dependency. Deliberate shortcuts carry a `# ponytail:` comment with their ceiling and upgrade path.

## Releases

Semantic Versioning, with the version in `mix.exs`. Before 1.0.0 a minor version may break things.

Release only from a green `develop`: push it, then check CI (`gh run list --branch develop --limit 1`, or `gh run watch <id> --exit-status`). A green local `mix precommit` is not enough, because CI builds on a clean runner. 0.13.0 to 0.13.2 shipped while CI was red.

```sh
git flow release start X.Y.Z
# bump mix.exs, move Unreleased in CHANGELOG.md to "## [X.Y.Z] - YYYY-MM-DD", commit
GIT_MERGE_AUTOEDIT=no git flow release finish -m Release-X.Y.Z X.Y.Z
git push origin develop main vX.Y.Z
bd dolt push
```

The `-m` message must not contain spaces: git flow 0.4.1 splits it.

## Language

Everything in the repository is British English: UI copy, documentation, comments, commits and beads. Established product terms keep their spelling, for example Backstage "catalog".
