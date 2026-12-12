# Spec 0009: Secret detection warning

- Status: implemented (tests: `test/idavoll/catalogue/secret_scan_test.exs`, `test/idavoll/catalogue_secret_risk_test.exs`, `test/idavoll_web/live/secret_warning_live_test.exs`, `test/idavoll_web/mcp/mcp_test.exs`)
- Source: threat model T15, TM-D4; follows spec 0007 (redaction)
- Bead: idavoll-2be.30

## Scope

In: a warning, never a block, when a registration or edit contains text that looks like a credential, in the web forms and in MCP. Over MCP the warning is an error that saves nothing until the call is repeated with `confirm_secret_risk: true` (spec 0004), so the user still decides.
Out: scanning existing assets, entropy based detection, blocking, scanning uploaded files (spec for uploads), automatic redaction.

## 1. Detection

Acceptance criteria:

1. One module `Idavoll.Catalogue.SecretScan` with a short list of named patterns: AWS access key id, GitHub token, Slack token, Stripe key, OpenAI and Anthropic keys, a PEM private key block, a JWT, and `password`/`secret`/`api_key`/`token` assignments with a non-trivial value. Each pattern has a stable name.
2. `scan/1` takes the text fields of a registration or edit (title, summary, usage notes, execution notes, external URL, revision content, prerequisite and access method text) and returns the list of `{field, pattern_name}` hits. It never returns the matched value.
3. Patterns are linear time (no catastrophic backtracking); input larger than the existing size limits is already rejected, and the scan has a test with a long adversarial string.

## 2. Behaviour in Ash

1. `register` and `update_asset` (and the revision-adding action) accept an argument `confirm_secret_risk` (boolean, default false).
2. If the scan has hits and `confirm_secret_risk` is false, the action fails with a dedicated error carrying the field and pattern names, not the values.
3. If it is true, the action succeeds and the paper trail records that the actor confirmed a secret warning, with the pattern names and fields (no values). It must not be possible to set the flag silently: the version row stores `secret_warning_confirmed` with names.
4. The scan runs inside the action, so the web and MCP cannot bypass it.

## 3. Web

1. On save with hits the form is re-rendered with a warning panel `#secret-warning` listing fields and pattern names, text "revoke the key at its provider; removing it here does not make it safe", a button "Save anyway" (`#confirm-secret-save`) and "Edit" to go back. The typed values are kept.
2. The registration and edit forms use `<.page>`, Lucide icons and existing components (ADR 0009).

## 4. MCP

1. `register_asset` and `update_asset` gain the optional boolean `confirm_secret_risk`, with a description telling the assistant to ask the user before setting it.
2. With hits and no confirmation the tool returns an error naming fields and patterns and the instruction to ask the user. With confirmation it saves.

## 5. Tests that must exist

1. Each pattern detected in a positive case and not in a plain-text negative case.
2. Action fails without the flag, succeeds with it, and the version row records names but never the value.
3. Web: warning appears, "Save anyway" saves; MCP: error then success with flag.
4. Adversarial long string completes quickly.

## 6. Implementation notes and deviations

- The scan is the Ash change `Idavoll.Catalogue.Changes.ScanForSecrets` on `register`, `update_details` and `replace_content`. Updates scan only the text the action sets, so unchanged older text is not flagged on every edit.
- The confirmation record uses the existing paper trail `details` metadata (no new column and no migration): the version row holds `details = {"secret_warning_confirmed": [{"field": ..., "pattern": ...}]}`. This keeps one audit mechanism (ADR 0006). The spec text "stores `secret_warning_confirmed`" is met by that key.
- The confirmation record never holds values. The version `changes` column still holds the saved attribute values, as for every audited field. That history is visible to the owner and, through the audited grant, to governance admins only, and `redact` (spec 0007) rewrites it. A confirmed secret is therefore as exposed as any other stored text until it is redacted.
- `update_asset_and_content` passes the flag to both actions and stays all or nothing.
- Prerequisite and access method text are reported under the field names `prerequisites` and `access_methods`.
- The web panel `#secret-warning` sits inside the form. "Save anyway" is a submit button carrying `confirm_secret_risk=true`; "Edit" dismisses the panel and keeps the typed values. The panel appears for the details form and the content form on the edit page.
- MCP errors say nothing was saved and tell the assistant to ask the user before retrying with `confirm_secret_risk: true`.
- Patterns are a short heuristic list. They produce false positives and misses; the warning never blocks.
