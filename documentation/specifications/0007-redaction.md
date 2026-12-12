# Spec 0007: Redaction of accidentally stored secrets

- Status: implemented (tests: `test/idavoll/catalogue_redaction_test.exs`, `test/idavoll_web/live/redaction_live_test.exs`)
- Source: domain model §4.1, invariants I3 to I7; threat model T20, S17, S21; follows spec 0006
- Bead: idavoll-c5m
- No new ADR: the append-only triggers already allow the `idavoll.redaction = 'on'` transaction flag (migration `20261210153024`), which this spec uses.

## Scope

In: redaction of an exact string everywhere it may be stored for one asset, with an audit record.
Out: pattern or range based redaction, undo, automatic secret detection, redaction across assets.

## 1. The action

Acceptance criteria:

1. `Asset.redact(secret, reason)` is an explicit update action. `secret` is sensitive, at least 6 characters, matched exactly and case-sensitively. All occurrences are replaced by `[redacted:<first 8 hex of SHA-256(secret)>]`.
2. It rewrites, in one transaction: the content of every revision of the asset, `usage_notes`, `execution_notes` and `external_url` of the asset, text fields of its access methods and prerequisites, and the `changes` column of its rows in `assets_versions`.
3. Revisions keep the SHA-256 of their original content in a new `original_sha256` column (set only when redacted); `content_sha256` is recomputed from the redacted content.
4. If nothing matched, nothing is written (no audit row, no version row) and the caller gets `{:error, :no_match}`.
5. It never changes `title`, `summary` or other metadata silently: if the secret occurs in a field not listed in criterion 2 it is not touched.

## 2. Who may redact

1. The asset owner, for their own asset. The reason is optional.
2. A governance admin, for any asset, only while an active `GovernanceAccess` grant for that asset exists (spec 0006), with a reason of at least 10 characters.
3. Everyone else is forbidden. A retired asset can still be redacted.

## 3. Audit record

1. New resource `AssetRedaction` with the single action `record`, append-only (database trigger, like `GovernanceAccess`): asset, actor, channel, reason, `secret_sha256` (full hash), `replacements` (map of location to count, for example `%{"revisions" => 3, "usage_notes" => 1, "history" => 2}`), `inserted_at`. The secret is never stored.
2. The record is written in the same transaction as the redaction. A failed redaction leaves no record (S18).
3. The asset page shows the owner a short redaction history (when, who, how many replacements). Governance admins see it on the governance asset page.

## 4. Database

1. The rewrite runs in the transaction with `SET LOCAL idavoll.redaction = 'on'` so the existing triggers on `asset_revisions` and `assets_versions` allow it. Outside that flag, `UPDATE` and `DELETE` are still rejected (S17).
2. The flag is inside the application trust boundary, so SQL injection could set it. This is accepted for now: `# ponytail: transaction flag, upgrade to a restricted DB role or SECURITY DEFINER function`.

## 5. Web

1. Owner: form "Redact a secret" on the asset page (secret, optional reason), with a confirmation of how many replacements were made. The secret field is `type=password`-like (not echoed back) and is never logged or put in flash messages.
2. Admin: same form on the governance asset page while the grant is active, reason required.

Implementation notes: the forms and history live in `IdavollWeb.RedactionComponents`. The reason field is named `redaction_reason` so it can be filtered from request logs (it may contain the secret). After each submit the input ids change, so the browser drops the typed secret. The count shown includes rewritten history rows.

## 6. Tests

- S21: secret absent from every revision, asset field, access method, prerequisite and `assets_versions.changes`; original hash kept; audit row present with correct counts and no secret.
- S17: `UPDATE` and `DELETE` on `asset_revisions`, `assets_versions` and `asset_redactions` still fail outside the flag.
- S18: no-match and unauthorised attempts leave no row; a failure mid-way rolls back everything.
- Permissions: owner yes, other member no, admin without grant no, admin with grant and reason yes, short admin reason no.
- Other assets containing the same string are untouched.
- LiveView: owner and admin forms, count shown, secret not present in the rendered page.

## Hardening (bead idavoll-2be.29, 2026-12-12)

1. **Keyed fingerprint.** `secret_sha256` now holds an HMAC-SHA256 of the secret with a key derived from `secret_key_base`, and the marker shows its first 8 hex characters. A plain SHA-256 of a short or guessable secret could be confirmed by hashing guesses; the keyed form cannot be checked without the application key. The column keeps its name; records made before this change hold a plain hash.
2. **Field limits.** The marker (19 characters) is longer than a short secret. If replacing would push a revision past 64 KiB or a field past its limit (name 120, description 500, usage notes 4,000, notes on where it runs 1,000, links and connector address 2,048, data statement 1,000 characters), nothing changes and the message says which field to shorten first.
3. **More places.** The name, description, connector address and data statement are redacted like the other fields, and the paper trail copies of them too. Tags that contain the secret (compared in their cleaned, lower-case form) are removed, because a marker is not a valid tag.
4. **What redaction cannot do.** It rewrites what Idavoll stores now. Backups, the PostgreSQL write-ahead log, replicas, logs shipped elsewhere and copies people already downloaded keep the secret. Redaction never replaces revoking the secret at its provider; the redaction form says so.
5. **Known ceiling.** The append-only triggers allow rewrites while the transaction-local setting `idavoll.redaction` is on. Any code running with the application's database role could set it. The upgrade path is a separate, restricted role or a `SECURITY DEFINER` function (`ponytail:` note in `RedactSecret`).

