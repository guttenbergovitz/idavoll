# ADR 0005: Asset concepts and storage

- Status: accepted
- Date: 2026-12-10
- Decision owner: Krzysztof Krzyś (charter review D10, charter Amendment 1)

## Context

Assets range from hosted web apps to pasted prompts and scripts. Contributors may have no repository or deployment. Merging "what it is", "how it arrived", "what Idavoll holds", "where bytes live" and "where it runs" into one field would block most of these cases. See `../architecture/asset-access-and-contribution.md`.

## Decision

1. Asset type, registration method, source representation, storage mechanism and execution environment are independent concepts in the model.
2. Storage is PostgreSQL only. Inline text and, later, small uploaded artifacts are stored in the database behind a storage behaviour, with size limits and a SHA-256 hash.
3. Idavoll never executes submitted content and has no execution environment of its own. Submitted content and URLs are untrusted.
4. Internally stored content is versioned. External references store a declared version string only.

## Consequences

- A snippet, an external link and a future upload share one asset model.
- Ceiling: large files bloat the database and backups. Upgrade path: an object-store backend behind the same behaviour when a real limit is hit.
- Uploads, repository import and discovery integrations can be added without changing the asset model.

## Note (2026-12, spec 0010)

Uploads are implemented as described: files up to 5 MB (25 MB per asset) are stored as `bytea` in `asset_artifacts` behind the `ArtifactStorage` behaviour, one per revision, with a SHA-256. The ceiling above holds: the files add to database size and backups. The table allows 16 MB per row only so that redaction can lengthen a text file; uploads stay at 5 MB. An object-store backend remains the upgrade path.
