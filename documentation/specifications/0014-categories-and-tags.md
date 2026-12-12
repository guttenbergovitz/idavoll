# Spec 0014: categories and tags

- Status: implemented (2026-12-12)
- Source: owner idea 2026-12-10, owner decisions 2026-12-12 (A, A, A)
- Bead: idavoll-2be.27

## Scope

In: one category per asset from a list governance administrators manage, up to ten free tags written by the owner, filtering by both in Discover and the governance overview, both in MCP.
Out: risk classification and policies built on categories (a later phase decides how, for example a "sensitive" flag), nested categories, renaming tags across assets, tag moderation.

## Decisions (owner, 2026-12-12)

1. Categories are a controlled list, managed like platforms (ADR 0012): built-ins seeded by a migration, administrators add and retire. One category per asset.
2. Tags are free, written by the owner, at most ten. The forms suggest tags already in use so people converge on the same words.
3. For now both serve finding things. Risk and policy use them later.

Category and asset type are independent: a script can belong to Finance or to HR (ADR 0005 keeps type, source and environment independent; category is one more independent axis).

## 1. Categories

1. A `Category` resource (Ash) with a stable `key`, `name`, `builtin` and `retired_at`. Business actions only: `add`, `retire`. Changes are audited with actor and channel (paper trail, append-only history).
2. Built-ins: Finance, HR and people, Sales, Customer service, Operations, Reporting and data, Documents and writing, Engineering and IT, Marketing, Legal and compliance, Other. `other` is the fallback and cannot be retired.
3. Only governance administrators add or retire. Every signed-in member reads the list.
4. Every asset has a category. Existing assets and registrations without one get `other`. A retired category cannot be chosen; assets that already have it keep it.

## 2. Tags

1. Stored as a list on the asset. Normalised on save: trimmed, lower case, spaces become `-`, anything other than letters, digits and `-` is removed, duplicates dropped.
2. Each tag is 2 to 30 characters after normalising. At most ten per asset. The database repeats the count limit.
3. Tags are owner-written text: escaped on every page, scanned for secrets like other text (spec 0009), returned under `user_content` over MCP.
4. Suggestions come only from assets the person can already see, so a suggestion never reveals a private asset.

## 3. Finding things

1. Discover filters by category and by tag, together with the existing words, type and order. Tags on cards and asset pages are links to Discover filtered by that tag.
2. The governance overview filters by category.
3. MCP: `register_asset` and `update_asset` accept `category` (a key) and `tags`; `get_asset` and `search_assets` return the category and tags; `search_assets` filters by `category` and `tag`.

## 4. Tests

Category actions and policies, seeded list and fallback, retired categories, tag normalising and limits (application and database), secret scan of tags, suggestions limited to visible assets, Discover and governance filters, forms, MCP arguments and output.
