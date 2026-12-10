# Spec 0005: Review fixes for retirement, MCP updates, confirmation and exact content

- Status: implemented (tests: `catalogue_sharing_test.exs`, `catalogue_pending_test.exs`, `pending_actions_live_test.exs`, `exact_content_test.exs`, `mcp_test.exs`)
- Source: owner review of commit cadb7d5
- Beads: idavoll-2be.17 to idavoll-2be.20

## 1. Retired assets follow invariant I3 (idavoll-2be.17)

The domain model already decides this: retired assets are hidden from discovery and readable only by their owner (and, once governance arrives, administrators). The code still let team members open them by direct link.

Acceptance criteria:

1. A team member who could read an asset before it was retired gets "not found" afterwards, on the web and through MCP.
2. The owner still sees it in My Apps and on its page.

## 2. MCP `update_asset` is all or nothing (idavoll-2be.18)

Acceptance criteria:

1. Detail changes and new content run in one database transaction. If the content change fails, the detail change is rolled back and no history row is left.

## 3. Human confirmation for consequential MCP actions (idavoll-2be.19, charter review D3, threat model TM-D1)

Sharing widens who can see an asset and retiring removes it from colleagues. An assistant that holds a `manage` token must not do either on its own.

Acceptance criteria:

1. Through MCP, `share_asset` and `retire_asset` do not change the asset. They record a pending request (asset, action, parameters, requesting token, expiry after 24 hours) and return a confirmation link.
2. The owner sees pending requests on the asset page and confirms or declines them in a browser session. Confirming runs the action with the owner as actor on the web channel, with the request id in the history details. Declining or expiry discards it.
3. Only the asset owner can confirm. A request is used once. An expired or declined request cannot be confirmed.
4. Registration and edits through MCP still need no confirmation (D3).

## 4. Exact content for assistants and downloads (idavoll-2be.20)

`get_asset` returns cleaned and bounded text for safety (S15). Code needs to be exact.

Acceptance criteria:

1. A new read-only MCP tool `get_asset_content(id, revision?, offset?)` returns the exact stored text in chunks of at most 16,000 characters, with `offset`, `next_offset`, `total_length`, `sha256` of the whole revision and a flag when the text contains control or bidirectional characters. It is labelled as user content.
2. The asset page offers "Download" for each revision: `text/plain`, `Content-Disposition: attachment`, `X-Content-Type-Options: nosniff`, same visibility rules as the page.
3. The downloaded bytes and the concatenated MCP chunks equal the stored revision and match its SHA-256.
