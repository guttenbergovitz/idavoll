# Spec 0006: Governance view, history and audited content access

- Status: implemented (tests: `test/idavoll/catalogue_governance_test.exs`, `test/idavoll_web/live/governance_live_test.exs`)
- Source: owner review of commit cadb7d5 (governance dashboard is P0); domain model §4.1, invariants I3 to I7; threat model T1, T15, T20, S22
- Beads: idavoll-2be.8 (read-only part). Redaction is a separate bead.
- Decision: ADR 0010

## Scope

In: governance index of all assets (metadata only), asset history, time-boxed audited access to the content of private assets.
Out: `redact` (own bead), early revocation of a grant, owner notification of governance access.

## 1. Governance index

Acceptance criteria:

1. A new read action `Asset.governance_index` returns every asset (any visibility, any lifecycle) with title, type, owner, visibility, lifecycle and timestamps. It never loads revisions, access URLs or notes.
2. Only a user for whom `governance_admin?/1` is true may run it. Members and anonymous callers are forbidden.
3. Ordinary read actions (`read`, `my_assets`, `marketplace`) are unchanged: a governance admin does not see other people's private assets through them (S22).
4. `/governance` lists the assets, filterable by visibility and lifecycle, inside `<.page>`. Members get "not found". The header shows the link only to governance admins.

   The route is in the authenticated LiveView session, but there is no separate governance router pipeline. The LiveViews gate the page by role, and Ash policies enforce the same access model.

   Rights are re-checked, not cached from mount: `IdavollWeb.GovernanceGuard` reloads the user before every event and message (including the content expiry message) and uses the fresh user as the actor. If the role was removed or the account disabled, sensitive assigns are cleared and the view navigates to the home page. The guard also runs before the periodic session check, so a demoted view is revoked within one check interval even when the user does nothing.

   Accepted: LiveView handles `lv:clear-flash` before event hooks. It exposes no data, so it is not worked around; a demoted view is revoked on the next real event, session check or expiry message.

## 2. Asset history

Acceptance criteria:

1. The governance asset page shows the paper trail of the asset (action, actor, channel, time, changed fields). The history facade returns changed field names only; field values, content bodies and secrets are not exposed.
2. The history is readable without a grant, because it holds metadata only.

## 3. Audited content access

Acceptance criteria:

1. New resource `GovernanceAccess` with the single action `open(asset, reason)`: records admin, asset, reason (at least 10 characters), `inserted_at` as the opened timestamp, and `expires_at` (15 minutes later). No generic update or destroy.
2. While a grant for the same admin and asset is active, the governance asset page shows revisions, access methods and prerequisites. Without an active grant it shows metadata only and the reason form. An open LiveView clears content and restores the reason form at expiry, and rechecks the grant before handling events.
3. An expired grant gives no access. Opening again needs a new reason and writes a new row.
4. Content is exposed through a dedicated read action (`view_content_as_governance`) whose policy requires an active grant. Ordinary content reads stay owner and share based.
5. `GovernanceAccess` rows are append-only: the database rejects `UPDATE` and `DELETE` (S17).
6. A failed `open` (no reason, not an admin) leaves no row; a successful one leaves exactly one (S18).
7. The grant list is visible to governance admins only. The owner does not see it (ADR 0010).
8. Every call carries the actor and the web channel.

## 4. Tests

- `test/idavoll/catalogue_governance_test.exs`: grant authorisation, reason validation, append-only trigger, metadata-only index/show and filters, ordinary-read isolation (S22), expiry and other-admin denial, names-only history and admin-only grant log.
- `test/idavoll_web/live/governance_live_test.exs`: role redirects, admin navigation, filters, escaped content and reasoned access flow.

## 5. Follow-ups (bead idavoll-2be.26, 2026-12-12)

1. **Ending a grant early.** "End access now" on the asset's governance page ends one's own grant; any governance administrator can end a colleague's open grant from the access log. Ending is a row in `governance_access_revocations` (append-only, at most one per grant), so the grant row never changes. An ended grant no longer gives content, downloads or redaction.
2. **Read log.** Each time content is shown on the governance page (once per connected page view) and each file download under a grant adds a row to `governance_content_reads` (`view` or `download`, append-only). The access log shows, per grant, when it was ended and by whom, and how often and when it was read, or "Content not read".
3. **Paging.** The overview shows 50 assets a page with Previous and Next. A new filter starts at page 1. Offset paging (`ponytail:` note in `Catalogue.page_governance_assets/3`).
4. Tests: `test/idavoll/governance_follow_ups_test.exs` and `test/idavoll_web/live/governance_follow_ups_live_test.exs`.

