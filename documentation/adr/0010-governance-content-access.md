# ADR 0010: Governance reads content only through time-boxed, reasoned grants

- Status: accepted (owner, 2026-12-10)
- Date: 2026-12-10
- Bead: `idavoll-2be.8`
- Spec: `documentation/specifications/0006-governance-view.md`

## Context

Governance admins must oversee all assets, but invariant I3 keeps private content with its owner. The domain model allows admin reads of private content only through an audited action with a reason.

## Decision

1. Admins see metadata and history of all assets without a grant.
2. Content of a private asset is readable only while an active `GovernanceAccess` grant exists: admin, asset, reason (at least 10 characters), valid for 15 minutes. Each grant is an append-only row.
3. Grants are visible to governance admins only. The owner is not notified.

## Considered options

- **Single read per reason:** strongest audit, but a reviewer must re-enter a reason on every page load.
- **Grant recorded only in the paper trail:** less code, but the policy would have to query version history, which is fragile.
- **LiveView session flag:** no durable audit and lost on reload.
- **Owner sees access log:** more transparency and a deterrent against misuse. Rejected by the owner for now.

## Consequences

- Owners cannot detect governance access themselves, so oversight of admins rests on the grant log and whoever audits governance. Revisit with owner visibility if the user base grows or trust demands it.
- The 15-minute window is a constant; make it configurable only when a requirement appears.
- Early revocation was added on 2026-12-12 (bead idavoll-2be.26) as its own append-only row, so grants stay unchanged. Actual reads under a grant (content shown, file downloaded) are recorded as well, so the log says what was done with access, not only that it was opened.
