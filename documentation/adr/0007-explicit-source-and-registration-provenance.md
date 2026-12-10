# ADR 0007: Explicit source representation and server-set registration provenance

- Status: accepted
- Date: 2026-12-10
- Decision owner: Krzysztof Krzyś (review of commit a098e2f)

## Context

ADR 0005 makes asset type, registration method, source representation, storage and execution environment independent. The first implementation derived `source_kind` from `registered_via` (`DeriveSource`). A registration through MCP (`registered_via: :mcp`) therefore fell into the "described" branch and silently dropped pasted content. The client could also claim any registration method, so MCP could pretend to be the web form.

## Decision

1. `source_kind` is an explicit input of `register` (`none`, `inline_text`, `external_url`). The client says what it is giving; the domain validates that the data agrees with it (invariant I10). It is never inferred from the registration method.
2. Content is accepted only with `source_kind: inline_text`. Content sent with any other source kind is an error, never silently discarded.
3. `inline_text` requires content (at most 64 KiB). `external_url` requires an http or https URL. An optional link is allowed alongside inline text.
4. `registered_via` is provenance set by the server. The web facade passes the mode the user chose (`web_form`, `snippet`, `external_reference`). Any registration through the MCP channel is recorded as `mcp`, whatever the client sends.

## Consequences

- MCP, REST and future upload or import methods register any source representation without new branches.
- Clients send one more field. The web form sets it from the selected mode.
- Validation errors name the mismatch instead of losing data.
