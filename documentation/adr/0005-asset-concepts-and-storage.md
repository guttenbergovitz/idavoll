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
