# Domain model: first vertical slice

Status: **Accepted direction, details Proposed**. Implements ADRs 0002 to 0006 and the slice in `../product/charter-review.md`, section 5. Covers only what the slice needs. Deferred concepts are listed at the end so nothing is designed out by accident.

## 1. Contexts and Ash domains

The modular monolith follows Ravner's split (ADR 0006): governance resources are Ash resources in Ash domains, the user record is plain Ecto from `phx.gen.auth`. Each context module is the stable facade that web, MCP and later REST call. Nothing outside a context touches `Repo`.

| Context facade | Ash domain | Resources | Plain Ecto |
| --- | --- | --- | --- |
| `Idavoll.Accounts` | `Idavoll.Accounts.AshDomain` | Team, TeamMembership, AccessToken | User (`phx.gen.auth`), OIDC client |
| `Idavoll.Catalogue` | `Idavoll.Catalogue.AshDomain` | Asset, AssetRevision, AccessMethod, Prerequisite, AssetShare, IdempotencyKey | none |

Both domains use `authorize :by_default`, `AshPaperTrail.Domain` and, for the catalogue, `AshAi` to expose MCP tools. Proposed: enforce context dependencies with the `boundary` compiler once the contexts exist (bead `idavoll-yx7`).

There is no separate Audit context. Audit history is the `AshPaperTrail` version tables of audited resources (section 4).

## 2. Actor and channel

Every Ash call passes an actor. The actor is the signed-in `%User{}` from the web session or the user behind a personal access token for MCP. The channel (`web`, `mcp`, `api`, `system`) and the request id travel in the Ash context and are written into every version row by a mixin modelled on Ravner's `Ravner.Governance.VersionActor`.

Authorisation lives in `Ash.Policy.Authorizer` policies on each resource. Router pipelines express the same model (ADR 0006). Hiding a button is never the only protection.

## 3. Resources

```mermaid
erDiagram
    USER ||--o{ TEAM_MEMBERSHIP : "belongs to"
    TEAM ||--o{ TEAM_MEMBERSHIP : has
    USER ||--o{ ACCESS_TOKEN : issues
    USER ||--o{ ASSET : owns
    ASSET ||--o{ ASSET_REVISION : "has revisions"
    ASSET ||--o{ ACCESS_METHOD : "is used via"
    ASSET ||--o{ PREREQUISITE : requires
    ASSET ||--o{ ASSET_SHARE : "shared with"
    TEAM ||--o{ ASSET_SHARE : receives
    USER ||--o{ IDEMPOTENCY_KEY : sends
```

Primary keys are UUID version 7 (`uuid_v7_primary_key :id` in Ash, UUIDv7 from Ecto for the user table). The asset id is the stable public identifier used in URLs, MCP responses and future integrations.

### Accounts

**User** (plain Ecto; session handling written by hand on the `phx.gen.auth` pattern, without passwords or magic links): `email` (citext, unique), `display_name`, `oidc_subject` (unique, null only for dev and test sign-in), `role` (`member` or `governance_admin`), `status` (`active` or `disabled`). No passwords in production (ADR 0003).

**Team** (Ash): `name` (unique), `slug` (unique, URL-safe). Actions: `create`, `rename`. Paper trail.

**TeamMembership** (Ash): `team_id`, `user_id`, `role` (`member` or `maintainer`). Unique on the pair. Actions: `add_member`, `change_role`, `remove_member`. Only maintainers and governance administrators. Paper trail.

**AccessToken** (Ash, arrives with the MCP feature, bead idavoll-2be.6): `user_id`, `name`, `token_hash` (SHA-256, unique; the secret is shown once), `scopes`, `expires_at`, `last_used_at`, `revoked_at`. Actions: `issue`, `revoke`, `touch`. Only the owner sees their tokens. Paper trail, never recording the secret.

### Catalogue

**Asset** (Ash, paper trail):

| Attribute | Concept (ADR 0005) | Notes |
| --- | --- | --- |
| `title`, `summary` | | Summary is the purpose in plain words |
| `asset_type` | Asset type | `web_app`, `script`, `snippet`, `prompt`, `llm_artifact`, `bot`, `mcp_server`, `automation`, `internal_api`, `browser_extension`, `dataset`, `document`, `other` |
| `registered_via` | Registration method | `web_form`, `snippet`, `external_reference`, `mcp`, `upload`, later `repository`, `api`, `discovery`. Set once by `register` |
| `source_kind` | Source representation | `none`, `inline_text`, `external_url`, `stored_artifact`, later `repository_ref` |
| `external_url` | Source representation | Required when `source_kind = external_url` |
| (implied) | Storage mechanism | `inline_text` lives in `AssetRevision.content`. `stored_artifact` lives in `AssetArtifact` (bytes in PostgreSQL behind `ArtifactStorage`; revision `content` is empty). External sources store nothing. Not an attribute until a second backend exists |
| `execution_environment`, `execution_notes` | Execution environment | `none`, `external_web`, `chat_platform`, `workflow_platform`, `user_machine`, `other`. Documented fact, never provided by Idavoll |
| `owner_id` | | User, required, set from the actor |
| `visibility` | | `private` or `teams` |
| `lifecycle` | | `experimental` or `retired` in the first slice (charter review D1) |
| `usage_notes`, `access_notes` | | Free text from the owner |
| `category_id` | Category | Required, from the governance-managed list; `other` by default (spec 0014) |
| `tags` | Tags | Up to 10 owner-written, cleaned to lower case letters, digits and `-` (spec 0014) |
| `retired_at` | | |

Actions: `register`, `update_details`, `replace_content`, `share_with_teams`, `make_private`, `retire`, and reads `my_assets`, `marketplace`, `get`, `all_for_governance`. No generic `update` and no `destroy`.

**AssetRevision** (Ash): an immutable snapshot of internally stored content. It plays the role of the charter's `AssetVersion`. The name avoids a clash with the paper trail's `*_versions` tables (ADR 0006). Attributes: `asset_id`, `number` (1, 2, 3 per asset), `content`, `content_sha256`, `declared_version`, `created_by_id`. Create-only.

**AssetArtifact** (Ash, spec 0010): one per revision of a `stored_artifact` asset. `revision_id` (unique), `asset_id`, `filename` (sanitised), `media_type` (decided from the content), `size_bytes`, `sha256` (bytes), `data` (`bytea`, never selected by default, never in a version table). Written only by the storage module inside the revision's transaction; append-only by trigger, except for an audited redaction of text files. Database checks: 1 byte to 16 MB (uploads are limited to 5 MB in validation, the margin lets redaction lengthen a file), `octet_length(data) = size_bytes`, 32-byte hash. The paper trail of the asset records the type, size and SHA-256 in `details`, never bytes or the file name.

**AccessMethod** (Ash): `asset_id`, `kind` (`open_link`, `copy_content`, `download`, `follow_instructions`, `connect`, `join_or_invite`, `request_access`), `label`, `url`, `instructions`, `position`. Managed through the asset's actions.

**Prerequisite** (Ash): `asset_id`, `kind` (`account`, `licence`, `group`, `network`, `software`, `other`), `description`. Managed through the asset's actions.

**AssetShare** (Ash, paper trail): `asset_id`, `team_id`, `shared_by_id`. Unique on the pair.

**IdempotencyKey** (Ash, internal): `user_id`, `key`, `request_hash`, `asset_id`. Unique on `(user_id, key)`. Written by the `register` action, never exposed.

## 4. Audit history

Audit is the paper trail, as in Ravner, with these settings on every audited resource:

- `change_tracking_mode :changes_only` and `store_action_name? true`, so each row says which business action ran and what changed.
- A version-actor mixin adds `actor_id` (no foreign key, so history survives user removal) and `channel`.
- Content bodies and token secrets are excluded with `ignore_attributes`.
- Version tables are append-only, enforced by a database trigger (I6).

Sign-in events are not resource changes. In the first slice they go to the log with the request id. A dedicated sign-in history is deferred.

### 4.1 Redaction and retention

Append-only history must not trap a secret pasted by mistake.

- `Asset.redact` replaces every exact occurrence of a secret in the asset's revisions, notes, external URL, access methods, prerequisites, text files, file names and version `changes` with a marker, and keeps the SHA-256 of each original revision, so the change stays provable without keeping the secret. The owner can redact their own asset. A governance administrator can redact any asset only while holding an active content grant, and must give a reason of at least 10 characters. Each redaction writes an append-only `AssetRedaction` record (who, when, why, secret hash, counts per location, never the secret) in the same transaction. Spec 0007.
- Retention of version history is configurable. Default is to keep everything. A purge job for history older than a configured period is added when an organisation needs it.

## 5. Invariants

"DB" means a constraint or trigger in a migration, so the invariant holds even if an action is wrong (ADR 0006).

| ID | Invariant | Enforced by |
| --- | --- | --- |
| I1 | Every asset has exactly one owner, and the owner is an active user at registration | DB: `owner_id NOT NULL` with FK. Ash: `register` sets owner from the actor and validates status |
| I2 | `visibility = teams` has at least one share. `private` has none | Ash: `share_with_teams` and `make_private` change both in one transaction |
| I3 | A person can read an asset only if they own it or belong to a team it is shared with. Governance administrators read **metadata** of every asset (title, type, owner, visibility, lifecycle, history). They read the **content** of a private asset (revisions, access URLs, notes) only through `Asset.view_content_as_governance` while holding an active, reasoned `GovernanceAccess` grant. The append-only grant is the audit record. An open governance LiveView clears content and rechecks access at expiry. Retired assets are hidden from the marketplace but stay readable to owners and administrators with an active grant for content | Ash read policies and the active-grant action filter; LiveView expiry recheck |
| I4 | Only the owner or a governance administrator can change, share or retire an asset | Ash policies on each action |
| I5 | Every successful audited action writes exactly one version row in the same transaction. A failed action writes none | AshPaperTrail. Test asserts both cases |
| I6 | Version rows are never updated or deleted, except by the audited `redact` operation (section 4.1) | DB: trigger rejecting `UPDATE` and `DELETE` on every `*_versions` table unless the transaction sets the `idavoll.redaction` flag, which only `Asset.redact` does (a restricted role or function is the upgrade path, spec 0007). The redaction is recorded in `asset_redactions` |
| I7 | Asset revisions are immutable and numbered without gaps per asset, except that `redact` may replace a revision's content | DB: unique `(asset_id, number)`, trigger rejecting `UPDATE` outside `redact`. Ash: create-only, next number computed under a lock on the asset |
| I8 | Inline content is at most 64 KiB and its hash matches | DB: `CHECK (octet_length(content) <= 65536)`. Ash change computes SHA-256 |
| I9 | URLs on assets and access methods use `http` or `https` only | DB: `CHECK (url ~ '^https?://')`. Ash validation of the full URI |
| I10 | `source_kind` and its data agree | Ash validations, plus DB `CHECK` for the URL case |
| I11 | Replaying `register` with the same key from the same person returns the original asset. Same key with a different payload is rejected | DB: unique `(user_id, key)`. Ash change compares `request_hash` |
| I12 | Nothing submitted is ever executed, evaluated or rendered as HTML | No code path does it. Test renders a snippet containing HTML and asserts it is escaped |
| I13 | Token secrets are never stored or logged in clear | Only the hash is persisted. Excluded from paper trail. Logger filter |

## 6. Actions in the first slice

Facade functions take the actor scope first and call the Ash action with that actor. Governance routes are gated by LiveView role checks and Ash policies, not a dedicated router pipeline. Governance history exposes changed field names only. `redact` is implemented (spec 0007).

| Facade function | Ash action | Slice step | MCP tool |
| --- | --- | --- | --- |
| `Catalogue.register_asset/3` | `Asset.register` | 1, 2 | `register_asset` |
| `Catalogue.update_asset/3` | `Asset.update_details`, `Asset.replace_content` | 3 | `update_asset` |
| `Catalogue.list_my_assets/1` | `Asset.my_assets` | 3 | |
| `Catalogue.share/3`, `make_private/2` | `Asset.share_with_teams`, `Asset.make_private` | 4 | |
| `Catalogue.request_action/5`, `list_pending/2`, `confirm_pending/2`, `decline_pending/2` | `PendingAction.request`, `open_for_asset`, `decide` | 4 | `share_asset`, `retire_asset` |
| `Catalogue.get_revision/3` | `Asset.get` with revisions | 6 | `get_asset_content` |
| `Catalogue.search_marketplace/3` | `Asset.marketplace` | 5 | `search_assets` |
| `Catalogue.get_asset/2` | `Asset.get` | 5, 6 | `get_asset` |
| `Catalogue.list_governance_assets/2` | `Asset.governance_index` | 7 | |
| `Catalogue.get_governance_asset/2` | `Asset.governance_show` | 7 | |
| `Catalogue.retire_asset/2` | `Asset.retire` | 3 | |
| `Catalogue.asset_history/2` | paper trail versions read (changed field names only) | 7 | |
| `Catalogue.open_governance_access/3`, `list_governance_accesses/2` | `GovernanceAccess.open`, `GovernanceAccess.for_asset` | 7 | |
| `Catalogue.governance_content/2` | `Asset.view_content_as_governance` | 7 | |
| `Catalogue.redact/4`, `list_redactions/2` | `Asset.redact`, `AssetRedaction.for_asset` | 7 | |
| `Accounts.create_team/2`, `add_member/3`, `issue_token/2`, `revoke_token/2` | Team, TeamMembership, AccessToken actions | 2, 4 | |

`register` returns duplicate candidates by title alongside the result. MCP tools are declared on the catalogue domain with explicit descriptions. Only the actions in the MCP column are exposed (Ravner's curated-tools rule).

## 7. Known ceilings

- Marketplace search is `ILIKE` on title and summary. Upgrade path: PostgreSQL full-text search with a `tsvector` column.
- Duplicate candidates are a title similarity check. Upgrade path: `pg_trgm` across title, summary and URL.
- Idempotency keys are purged after 24 hours. This is the first Oban job, if a scheduled job is needed at all.
- Team membership is managed inside Idavoll. Upgrade path: sync from identity-provider groups.
- Ash adds compile time. Watch it and keep resources small (ADR 0006).

## 8. Deferred, deliberately not modelled yet

From the charter entity list and Amendment 1: Organisation as a table (ADR 0002), SourceReference for repositories, Deployment, Integration, DataClassification, RiskAssessment, Policy, PolicyEvaluation, Evidence, Finding, Waiver, Publication beyond team sharing, ownership attestation and expiry, reconciliation, provenance records for declared, observed and inferred facts (charter review D4), sign-in history, first-party usage events (plain Ecto, stop line). Each gets its own section and migration when its feature starts.
