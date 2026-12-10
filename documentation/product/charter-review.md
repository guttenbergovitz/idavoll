# Charter review (Phase 0)

Tracks bead `idavoll-crw`. Input: `charter.md`. Purpose: list conflicts, weak assumptions and open decisions for human review before any domain code. Decisions marked **D#** need an owner answer and become ADRs.

## 1. Confirmed facts vs assumptions

Confirmed (checked in this repo or in `../ravner`):

- Repo is a Phoenix 1.8 / LiveView scaffold with quality gates. No domain code, no mailer, no Oban, no OpenTelemetry, no auth.
- Ravner exposes MCP (`/mcp`, AshAi), JSON:API with OpenAPI (`/api`), scoped API tokens, OIDC SSO, and its own "Application" and ownership model. Ravner has no `LICENSE` file.
- Ravner knows nothing about Idavoll.

Assumptions not yet verified:

- Ravner can supply the observed facts and evidence that charter section 13 lists. Verification is bead `idavoll-z1q`.
- Ménagerai and VibeStack exist as described and are relevant. Assessment is bead `idavoll-m10`. Nothing in this review depends on them.
- Employees will register software voluntarily if registration is easier than Shadow IT. This is the central product bet and is untested (see risk R1).

## 2. Conflicts and weak points in the mandate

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
| R5 | Orphaned ownership gives false assurance. | Attestation expiry, identity lifecycle sync (D5). |
| R6 | Provenance omitted from the first schema, forcing data rewrites. | D4 before the first migration. |
| R7 | Coupling to Ravner through shared concepts or database. | Constraints already recorded in `idavoll-4d2` and `idavoll-qxn`. |

## 4. Decisions needed

| ID | Question | Recommendation |
|---|---|---|
| D1 | How to model lifecycle, publication, governance and runtime status? | Four independent fields. Lifecycle: draft, experimental, community, managed, retired, archived, with allowed transitions in code. Publication: visibility scope and state, independent of lifecycle. Governance status: derived from policy evaluations, never hand-set. Runtime status: observed only. Reconcile the diagram with this in the domain model. |
| D2 | Which clients ship in Phase 1? | LiveView and MCP. REST in Phase 1 only as the minimum needed by the integration contract. |
| D3 | Confirmation model for consequential MCP operations? | Propose and confirm. Confirmation by a human web session. Experimental registration stays single-step. |
| D4 | Provenance model? | Governance-relevant facts are records with value, kind (declared, observed, inferred), source and timestamp. Plain columns only for descriptive data. |
| D5 | Ownership verification? | Owners attest periodically. Attestation expiry downgrades "verified ownership". IdP lifecycle sync is later. |
| D6 | Authentication in Phase 1? | OIDC as the production path, with a dev-only local login. API and MCP use scoped service tokens, like Ravner. Avoid building a password product. |
| D7 | Tenancy shape? | `organisation_id` on every tenant table, one organisation per deployment, scoping enforced in context functions and covered by tests. No row-level security or multi-tenant infrastructure yet. |
| D8 | UI design system? | Bead `idavoll-261` (Synergy vs adapt vs own). Audience is non-technical employees. |
| D9 | Licence? | Bead `idavoll-6ka`. Owner decision. |

## 5. Proposed smallest useful vertical slice

Scope: one organisation, authenticated identities, teams, assets, ownership, audit trail. No policies, evidence, publication workflow or integrations.

- **Domain:** Organisation, Identity, Team, SoftwareAsset (type, name, purpose, lifecycle fixed to experimental at registration), Ownership (business and technical owners), AuditEvent (append-only, written in the same transaction as the change).
- **Operations (domain services):** register (idempotency key, returns duplicate candidates), search, get, update, retire.
- **Clients:** LiveView (Discover, My Apps, Register) and MCP (`search_assets`, `register_asset`, `get_asset`, `update_asset`, `retire_asset`). Both call the same domain service.

Measurable acceptance criteria:

1. Registering an asset without any repository or deployment succeeds through both clients.
2. Replaying `register_asset` with the same idempotency key returns the same asset id and creates no second record.
3. Registering a similar asset returns duplicate candidates and still lets the caller proceed.
4. Every mutation creates exactly one AuditEvent in the same transaction, and a failed mutation creates none.
5. A user in organisation A can never read or change organisation B data (test for every context function).
6. An asset must have a business owner and a technical owner to register.
7. The same behaviour holds through LiveView and MCP (shared contract tests).
8. The slice runs with no Ravner, Backstage, Git or LLM configured.
9. Time from "start register" to "asset persisted" is recorded as a `:telemetry` event.

## 6. Next steps after review

1. Owner answers D1 to D9 (or defers with a reason).
2. Update `idavoll-4d2` (domain model) and `idavoll-qxn` (MVP criteria) with the answers.
3. Write ADRs for the accepted decisions, then the threat model (`idavoll-mjd`) before any exposed interface.
