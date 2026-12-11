# Spec 0013: usage counters

- Status: implemented (2026-12-11)
- Source: asset access model section 3.4 (usage signals), owner review cadb7d5 P1
- Bead: idavoll-2be.21

## Scope

In: counting how often an asset is viewed, opened, copied, downloaded and read by an assistant over MCP, showing the owner those numbers, and ordering Discover by how often things are taken.
Out: who used what, unique users, per-team breakdowns, external usage analytics, a retention job, charts, exports.

## Decision on privacy (owner, 2026-12-11)

Idavoll keeps **counts only**: per asset, kind and day. No person is stored, so the counters hold no personal data and cannot answer who opened what. This closes the open question of the access model ("is a first-party opens counter acceptable... it records who opened what"): the counter does not record who. Counting who would need the organisation's agreement, a retention period and an access rule, and is not part of this spec.

## 1. What is counted

1. Kinds: `view` (the asset page was shown to a connected browser), `open` (the Open link was clicked), `copy` (the Copy button copied text), `download` (a text or file download was served), `mcp` (an assistant read the asset with `get_asset`, or started reading its content with `get_asset_content`).
2. The owner's own actions are never counted. Governance reads through a grant are audited by spec 0006 and are not counted as use.
3. Reading content in chunks counts once: only the chunk at offset 0.
4. One person adds at most 3 counts a minute for one asset and kind, so reloading a page does not inflate a number. The per-person key lives only in memory for that minute and is never stored.
5. A failure to count never fails the request.

## 2. Storage

1. Table `asset_usage_daily` with primary key (`asset_id`, `day`, `kind`) and `count`. Plain Ecto, not Ash (the stop line of ADR 0006).
2. Database constraints: known kinds, non-negative count, rows deleted with the asset. A test asserts the table has no column that could hold a person.
3. Increments are one upsert (`INSERT ... ON CONFLICT DO UPDATE SET count = count + 1`).

## 3. Display

1. The owner sees "Last 30 days" on the asset page: views, opens, copies, downloads, reads by an assistant, with a note that these are clicks by other people and show interest, not that it worked. Other people do not see the numbers.
2. Discover has an order "Most taken": opens, copies, downloads and assistant reads in the last 30 days, then newest. Views are not part of it. Cards with at least one show "N opens" with a tooltip that says what is included.
3. The interface says "opens", never "users".

## 4. Tests

`test/idavoll/usage_test.exs` (counting rules, owner exclusion, rate limit, window, constraints, no person column, cascade) and `test/idavoll_web/usage_counters_test.exs` (page view only when connected, open and copy events, owner panel, downloads, MCP first chunk only, Discover order and label).

## 5. Limits and follow-ups

- No retention job. A row is tiny (one per asset, kind and day), so this can wait until a job runner exists.
- The rate limit is per node (ADR 0006 notes the same for other limits). On several nodes a person could add a few more counts.
- Counts are not unique people. A single person who opens something ten times a day, a minute apart, adds ten.
