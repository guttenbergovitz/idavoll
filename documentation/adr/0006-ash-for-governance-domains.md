# ADR 0006: Ash for governance domains, as in Ravner

- Status: accepted
- Date: 2026-12-10
- Decision owner: Krzysztof Krzyś ("it has to be a family", bead idavoll-e9o)

## Context

Idavoll and Ravner are one product family. Ravner models governance with Ash (`ash`, `ash_postgres`, `ash_phoenix`, `ash_paper_trail`, `ash_ai`) and keeps high-volume runtime paths on plain Ecto and Oban (Ravner `AGENTS.md`, Ravner ADR 0005). Idavoll's core is governance in exactly that sense: ownership, sharing, lifecycle and audit. HovoPanel removed Ash (HovoPanel ADR 0008) because of compile time and DSL overhead. That risk is accepted here in favour of one shared pattern across the family.

## Decision

Follow Ravner's split.

1. **Ash** for governance resources: teams, memberships, access tokens and the whole catalogue (assets, revisions, access methods, prerequisites, shares).
2. **Plain Ecto** for the user record produced by `phx.gen.auth` and for future high-volume paths (usage events, discovery ingestion), which bypass Ash unless an ADR moves the stop line.
3. `use Ash.Resource` is a foundation only. A resource is complete when it has explicit business actions (for example `register`, `share_with_teams`, `retire`, not a generic update), `Ash.Policy.Authorizer` policies, an actor on every call where authorisation matters, and `AshPaperTrail` history where audit is required.
4. Context modules (`Idavoll.Accounts`, `Idavoll.Catalogue`) stay as stable facades. Web, MCP and later REST call the facades or the Ash actions behind them, never `Repo`. This is how ADR 0004's "same domain services" is realised.
5. Domains use `authorize :by_default`. Router pipelines and Ash policies must express the same access model. A deliberate difference is documented in the change.
6. Audit history uses `AshPaperTrail` with a `VersionActor`-style mixin, as in Ravner, extended with the channel (`web`, `mcp`, `api`, `system`).
7. MCP is served by `AshAi.Mcp.Router` behind a dedicated authenticated pipeline, exposing only curated actions with explicit descriptions.
8. Admin and owner forms use `AshPhoenix.Form`.
9. Dependency versions track Ravner's lock where compatible, but never below a version with a known security advisory. Ravner's ash 3.39.2 is affected by EEF-CVE-2026-141127 and EEF-CVE-2026-118894 (authorisation bypasses), so Idavoll requires ash 3.40.1 or later. Other versions at the time of writing: ash_postgres 2.16, ash_phoenix 2.3, ash_paper_trail 0.8, ash_ai 1.0 when MCP arrives. `ash_json_api` and `open_api_spex` are added with the REST API, not before. `mix hex.audit` in CI enforces this.

## Consequences

- One mental model and one set of agent rules across Idavoll and Ravner. Patterns such as the version actor mixin and the MCP auth plug can be ported, not reinvented.
- Longer compile times and a DSL to learn. Mitigation: keep resources small, keep high-volume code out of Ash.
- Database-level invariants from `../architecture/domain-model.md` (append-only triggers, `CHECK` constraints, unique keys) are kept in migrations in addition to Ash validations, so they hold even if an action is wrong.
- Ash's own version resources would collide with the charter's `AssetVersion` name. Content snapshots are therefore called `AssetRevision`.
