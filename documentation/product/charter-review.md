# Charter review (Phase 0)

Tracks bead `idavoll-crw`. Input: `charter.md`. Purpose: list conflicts, weak assumptions and open decisions for human review before any domain code. Decisions marked **D#** need an owner answer and become ADRs.

## 1. Confirmed facts vs assumptions

Confirmed (checked in this repo or in `../ravner`):

- Repo is a Phoenix 1.8 / LiveView scaffold with quality gates. No domain code, no mailer, no Oban, no OpenTelemetry, no auth.
- Ravner exposes MCP (`/mcp`, AshAi), JSON:API with OpenAPI (`/api`), scoped API tokens, OIDC SSO, and its own "Application" and ownership model. Ravner has no `LICENSE` file.
- Ravner knows nothing about Idavoll.

Assumptions not yet verified:

- Ravner can supply the observed facts and evidence that charter section 13 lists. Checked 2026-12-12 (bead `idavoll-z1q`): partly. Inventory is readable over REST and MCP, findings arrive only as alerts, and there are no inventory events. See `documentation/architecture/ravner-integration-contracts.md`.
- Ménagerai and VibeStack exist as described and are relevant. Assessment is bead `idavoll-m10`. Nothing in this review depends on them.
- Employees will register software voluntarily if registration is easier than Shadow IT. This is the central product bet and is untested (see risk R1).

## 2. Conflicts and weak points in the mandate

Written before Amendment 1. Item 3 (three clients) is superseded by D2. Items 9 and 10 (verified dates, ownership continuity) are deferred by the owner. The remaining items stand.

1. **Lifecycle diagram contradicts the "separate dimensions" rule (sec. 9).** The diagram turns "Publish" into a lifecycle transition (Experimental to Community) and "Production graduation" into another (Community to Managed). That merges lifecycle, publication and governance tier into one state machine, which the same section forbids. Needs a decision, see **D1**.
2. **Eighteen entities versus YAGNI (sec. 8 vs sec. 7).** Phase 1 needs roughly Organisation, Identity, Team, SoftwareAsset, Ownership, AuditEvent. The rest (Policy, PolicyEvaluation, Evidence, Finding, Waiver, RiskAssessment, DataClassification, Deployment, Integration, Publication) belong to Phases 2 and 3. Design all eighteen on paper, build six.
3. **Three clients in the MVP (sec. 17).** Phase 1 lists LiveView, REST and MCP. The MCP-first thesis is the differentiator, so MCP and LiveView must ship. REST can be deferred or generated from the same contract. See **D2**.
4. **"Explicit confirmation" cannot be enforced server-side (sec. 10).** In the sequence diagram the confirmation happens between user and agent. The server cannot tell a human confirmed. A compromised or prompt-injected agent can call `register_asset` directly. Registration as Experimental is low-risk and reversible, so plain authenticated calls suffice there. For consequential operations (`submit_for_publication`, `request_graduation`, `retire_asset`) use a two-step propose and confirm flow where the confirm step requires a human session (web UI or one-time link). See **D3**.
5. **Idempotency and duplicate detection are two different mechanisms (sec. 10).** Idempotency needs a client-supplied key. Duplicate detection is an advisory search over name, source URL, owner and similar fields and has no reliable key for assets without a repository (sec. 5). Specify both separately.
6. **Provenance must exist from the first migration (sec. 8, 12).** "Unknown must never silently become Pass" and "declared vs observed vs inferred" require every governance-relevant fact to carry a source and a kind. Retrofitting that later means rewriting data. See **D4**.
7. **Stack list versus dependency rule (sec. 7).** Oban, OpenTelemetry and PubSub are "preferred" but dependencies must be justified. Resolution: use `:telemetry` events from day one (already in Phoenix) for the metrics in sec. 16, add the OpenTelemetry exporter when there is a collector to talk to, add Oban with the first durable job.
8. **Notifications need a delivery channel (sec. 11).** Core navigation includes Notifications, but the scaffold was generated without a mailer. Phase 1 should offer in-app notifications only. Email or chat delivery is a later decision.
9. **"Last verified date" has no definition (sec. 11).** Proposal: the date the owner last re-attested the metadata. Needs a verification concept (attestation) in the model.
10. **Ownership continuity needs identity lifecycle (sec. 12, 16).** "Assets with verified ownership" and "ownership continuity" depend on knowing when an owner leaves. That requires syncing with the identity provider or an attestation expiry, otherwise orphaned assets stay "owned". See **D5**.
11. **Asset type extensibility (sec. 5).** Per-type tables would fight "extensible types". Proposal: one `software_assets` table with a `type` and a validated `attributes` map per type, with a documented schema per type.
12. **Idavoll is an injection vector (sec. 15).** MCP tools return asset metadata that other agents will read. Metadata written by one employee can carry prompt injection aimed at another employee's agent. The threat model must cover output, not only input.
13. **Licence affects adoption (sec. 19).** AGPL-3.0 is commonly blocked by corporate legal teams, which matters for a self-hosted enterprise tool. Apache-2.0 and MPL-2.0 raise less friction but allow closed forks. Decision is the owner's and is tracked in `idavoll-6ka`. Current status: unlicensed, like Ravner.

## 3. Critical risks

| ID | Risk | Mitigation direction |
|---|---|---|
| R1 | Nobody registers (cold start, friction). Discovery is useless with five assets. | One-call MCP registration, value before governance, import paths, measure time to register from the start. |
| R2 | Scope creep from eighteen entities, three clients and a policy engine. | Vertical slice below. Defer entities and REST. |
| R3 | Agent confirmation can be bypassed or forged. | Item 4 above. |
| R4 | Metadata becomes a prompt-injection channel. | Threat model, output encoding and length limits in MCP responses. |
| R5 | Orphaned ownership gives false assurance. | Deferred by the owner (D5). Revisit after the first slice shows real usage. |
| R6 | Provenance omitted from the first schema, forcing data rewrites. | D4 before the first migration. |
| R7 | Coupling to Ravner through shared concepts or database. | Constraints already recorded in `idavoll-4d2` and `idavoll-qxn`. |

## 4. Decisions (all Proposed unless stated)

Owner accepted D2, D6, D7 and D10 on 2026-12-10. They are recorded as ADRs 0002 to 0005.

Revised after Amendment 1 of the charter (2026-12-10). The owner has settled direction (enablement-first, several contribution methods, single organisation, deferrals). The rest below is **Proposed**, not decided.

| ID | Question | Proposal | Status |
| --- | --- | --- | --- |
| D1 | Lifecycle, publication, governance, runtime status | Independent fields. Start with lifecycle and visibility only. Governance and runtime status are added when the deferred capabilities arrive. Reconcile the charter diagram in the domain model. | Proposed |
| D2 | Clients in the first slice | Web (LiveView) and MCP, both calling the same domain services. REST is added when a client needs it. | Accepted 2026-12-10, ADR 0004 |
| D3 | Confirmation for consequential MCP operations | Registration and edits need no extra step. Destructive or visibility-widening operations get a confirm step by a human session. | Proposed |
| D4 | Provenance of facts | Needed before deferred policy and reconciliation work, not for the first slice. Record registration method on every audit event now. Full declared, observed and inferred records come with evidence. | Proposed |
| D5 | Ownership verification and expiry | Deferred by the owner. First slice has an authenticated owner and an audit trail only. | Deferred |
| D6 | Authentication | OIDC for the production path with a dev-only local login. Service tokens for MCP and API. | Accepted 2026-12-10, ADR 0003 |
| D7 | Tenancy | Single organisation per deployment. One organisation record, no `organisation_id` on every table. Adding multi-tenancy later is a migration, accepted as a cost. | Accepted 2026-12-10, ADR 0002 |
| D8 | UI design system | Ravner's visual language, Idavoll's own small component set, one page frame, Lucide only. Accepted 2026-12-10, ADR 0009. | Accepted |
| D9 | Licence | Tracked in bead `idavoll-6ka`. Unlicensed until the owner decides. | Open |
| D10 | Concept separation and storage | Asset type, registration method, source representation, storage mechanism and execution environment are independent. PostgreSQL-only storage with a storage behaviour. See `../architecture/asset-access-and-contribution.md`. | Accepted 2026-12-10, ADR 0005 |
| D11 | Access methods and prerequisites as data | Owners document how to use an asset. Idavoll displays it and never executes or grants access. | Proposed |

## 5. First vertical slice

Goal: the smallest product that validates voluntary adoption. One organisation, authenticated identities, teams, assets.

The slice must demonstrate, end to end:

1. Register an asset through MCP or the web interface.
2. Associate it with an authenticated owner.
3. Manage it through My Apps.
4. Share it with a team.
5. Discover it through the internal marketplace.
6. Access its documented usage or execution mechanism.
7. Make it visible to governance administrators.
8. Maintain an auditable history.

Contribution methods in the slice: manual web registration, direct snippet submission, external reference, MCP registration. File upload, repository import, third-party REST and discovery integrations are designed for, not built.

Out of the slice: ownership expiry, reconciliation, policy evaluation, publication workflow beyond team sharing, Backstage, Ravner, usage analytics integrations.

Measurable acceptance criteria (Proposed):

1. A user with no repository and no AI assistant registers a snippet through the web interface and sees it in My Apps.
2. The same asset can be registered with an external URL and documented access steps, through the web interface and through MCP, with the same result.
3. The registered asset has an authenticated owner. The owner cannot be blank.
4. Sharing with a team makes the asset appear in the marketplace for members of that team, and for nobody else. A test covers a non-member.
5. The asset page shows its documented access methods and prerequisites. Copying a snippet and following an external link are possible from the page.
6. A governance administrator can list and open every asset regardless of sharing.
7. Every create, edit, share and retire action writes exactly one audit event in the same transaction, recording the registration method and actor. A failed action writes none.
8. Replaying the same registration with the same idempotency key does not create a second asset.
9. Submitted snippets and URLs are treated as untrusted: text is rendered escaped, URLs are limited to http and https, and nothing submitted is executed. A test covers HTML in a snippet.
10. The slice runs with no Ravner, Backstage, Git provider or LLM configured.
11. Time from starting registration to a persisted asset is emitted as a `:telemetry` event.

## 6. Next steps

1. Review the Proposed decisions above and `../architecture/asset-access-and-contribution.md`.
2. Update `idavoll-4d2` (domain model), `idavoll-qxn` (slice) and `idavoll-mjd` (threat model) from them.
3. Write ADRs for the decisions the owner accepts.
