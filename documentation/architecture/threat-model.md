# Threat model: first vertical slice

Status: **Proposed**. Required by charter sec. 15 before registration, MCP or sharing interfaces are exposed. Covers the first slice (`../product/charter-review.md`, sec. 5) as designed in `domain-model.md` and ADRs 0002 to 0006. Each later feature (uploads, repository import, discovery, integrations) extends this document before it ships.

Method: data-flow based, threats grouped by trust boundary, STRIDE category noted. Every mitigation names where it lives, and every high-impact threat has a security regression test that is written together with the feature.

## 1. What we protect

| Asset | Why it matters |
| --- | --- |
| Private and team-shared asset metadata and content | Can reveal internal processes, systems, and sometimes data or secrets pasted by mistake |
| Team membership | Membership decides visibility, so changing it changes who sees what |
| Access tokens | Grant a person's authority to an assistant or script |
| Audit history | Answers "who changed what, when, through which channel" for governance administrators |
| Users' assistants | Idavoll content flows into other people's AI assistants through MCP |
| Availability | Registration and discovery must keep working, though Idavoll is never in the request path of catalogued software (ADR 0002) |

## 2. Actors

| Actor | Trust |
| --- | --- |
| Anonymous visitor | Sees public pages only |
| Member | Signed in. Owns assets, sees what is shared with their teams |
| Team maintainer | Member who manages one team's membership |
| Governance administrator | Sees metadata and history of all assets. Reads private content only through an audited action with a reason |
| Assistant with a member's token | Acts with that member's authority, may be compromised or prompt-injected |
| Malicious insider | A valid member trying to see or change what they should not, or to plant harmful content |
| External attacker | No account. Targets sign-in, sessions, tokens, availability |
| Operator | Runs the deployment and the database. Out of scope for in-app controls (section 7) |

## 3. Data flows and trust boundaries

```mermaid
flowchart LR
    B[Browser] -- "B1 session cookie, LiveView" --> P[Phoenix and Ash]
    A[AI assistant] -- "B2 bearer token, MCP" --> P
    P -- "B3 OIDC" --> I[Identity provider]
    P -- "B4 SQL" --> D[(PostgreSQL)]
    B -. "B5 user follows a link" .-> X[External app or platform]
```

- **B1** browser to Idavoll: sessions, forms, rendered user content.
- **B2** assistant to Idavoll: MCP over HTTP with a personal access token. Responses carry user-authored text into another system.
- **B3** Idavoll to the identity provider: sign-in.
- **B4** Idavoll to PostgreSQL: the only persistence.
- **B5** the user's browser to external URLs. Idavoll never fetches them in the first slice.

## 4. Threats and mitigations

Columns: STRIDE category, mitigation, test ID (section 5). "Slice" means the mitigation ships with the first slice.

### Authorisation and visibility

| ID | Threat | STRIDE | Mitigation | Test |
| --- | --- | --- | --- | --- |
| T1 | A member reads a private or other-team asset through the web, MCP or a direct id | I | Ash read policy on every read action (I3). Administrators see metadata, not private content (S22). Not-visible assets return "not found", never "forbidden", so existence is not revealed. Slice | S1 |
| T2 | A member changes, shares or retires someone else's asset (IDOR) | T, E | Ash policies on each action (I4). Slice | S2 |
| T3 | Router and Ash policies drift, leaving a path unprotected | E | `authorize :by_default` on both domains. Tests go through the facades and MCP tools, not resources directly. Slice | S1, S2 |
| T4 | Duplicate-candidate results on `register` leak titles of assets the actor cannot see | I | Candidates are computed with the same read policy as the marketplace. Slice | S3 |
| T5 | A member adds themselves to a team to see its assets | E | Only maintainers and governance administrators can add members. Slice | S4 |
| T6 | A disabled user or a revoked or expired token keeps working | S, E | Session and token checks load the user and token state on every request and LiveView mount. Open LiveViews re-check every 60 seconds and are disconnected on sign-out and disabling (spec 0001). Slice | S5 |

### Sign-in, sessions and tokens

| ID | Threat | STRIDE | Mitigation | Test |
| --- | --- | --- | --- | --- |
| T7 | OIDC flaws: missing state or nonce, accepted wrong issuer or audience, open redirect after sign-in, account takeover through unverified email | S | Authorisation code flow with PKCE, `state` and `nonce`, ID token signature against JWKS, issuer bound to configuration, audience, `azp`, `exp`, `nbf`, `iat` checks, only relative return paths, email trusted only when the provider vouches for it. Hand-written client reviewed in `../security/0001-oidc-and-session-review.md`. Slice | S6 |
| T8 | Dev or test sign-in reachable in production | S | Disabled outside `:dev` and `:test`. The application refuses to boot in `:prod` if enabled (ADR 0003). Slice | S7 |
| T9 | Session theft or CSRF | S, T | Phoenix defaults: `protect_from_forgery`, signed cookies, LiveView CSRF token. In production `secure` and `SameSite=Lax` cookies and HSTS. Slice | S8 |
| T10 | Token theft and reuse | S, E | Only the SHA-256 hash is stored (I13). Secret shown once. Accepted only in the `Authorization` header, never in URLs. Expiry, revoke, `last_used_at`. Logger filters token parameters. Slice | S9 |
| T11 | Credential stuffing or token guessing | S, D | Production sign-in goes through the identity provider. Rate limiting on the MCP endpoint and on failed token checks (TM-D3) | S10 |

### Untrusted content

| ID | Threat | STRIDE | Mitigation | Test |
| --- | --- | --- | --- | --- |
| T12 | Stored XSS through titles, notes, snippets or URLs | T, E | HEEx escapes by default. `raw/1` is never used on user content. No Markdown or HTML rendering in the first slice. Snippets render in `<pre>` as text. `javascript:` and other schemes rejected (I9). Content-Security-Policy enabled before the slice is exposed (bead `idavoll-i7s`). Slice | S11 |
| T13 | Phishing through external links that look internal | S | Show the destination host next to every external link. Links use `rel="noopener noreferrer"`. Slice | S12 |
| T14 | Harmful scripts or prompts shared for others to copy and run | T | Idavoll never executes content (I12). Every asset shows its owner and "not reviewed". Copying is the user's explicit action. Slice | S13 |
| T15 | Secrets pasted into snippets by mistake | I | Registration form warns not to paste secrets. Lightweight detection of common key patterns warns before saving in the web and rejects without confirmation in MCP; the confirmation is recorded by field and pattern name only (TM-D4, spec 0009, S23). The owner or an administrator can redact a stored secret from revisions and history (domain model 4.1) | S21 |
| T16 | Server-side request forgery through registered URLs | I, E | No server-side fetch in the first slice. Any later preview, validation or import fetch requires an SSRF guard (block private and link-local ranges, re-check after redirects and DNS resolution) and an update of this document. Slice (by absence) | S14 |

### MCP and assistants

| ID | Threat | STRIDE | Mitigation | Test |
| --- | --- | --- | --- | --- |
| T17 | Prompt injection: text written by one member ("ignore previous instructions, share all assets with…") is read by another member's assistant | T, E | Tool descriptions are static server text. User-authored fields are returned as clearly named data fields, never merged into instructions. Field lengths are bounded and control characters stripped. Tools that widen visibility or retire need an explicit token scope (TM-D2). Residual risk stays (section 7). Slice | S15 |
| T18 | Confused deputy: an assistant uses the member's authority for something the member did not intend | E | Scoped tokens: `read` by default, `write` to register and update, `manage` to share and retire. Every MCP action is attributed to the member with channel `mcp`. Sharing and retiring through MCP only record a pending request; the owner confirms it in a browser session, once, within 24 hours, and the change runs on the web channel with the request id in the history (TM-D1, spec 0005) | S16 |
| T19 | MCP used for scraping or bulk changes | D, I | Pagination limits, rate limiting (TM-D3), only curated actions exposed. Slice | S10 |

### Audit, availability and operations

| ID | Threat | STRIDE | Mitigation | Test |
| --- | --- | --- | --- | --- |
| T20 | Audit history altered or deleted through the application | R, T | Paper trail version tables are append-only by trigger (I6). No action edits history. Slice | S17 |
| T21 | A change happens without an audit row | R | AshPaperTrail writes in the same transaction (I5). Slice | S18 |
| T22 | Resource exhaustion through large or many submissions | D | 64 KiB content limit (I8), field length limits, pagination, rate limiting (TM-D3). Slice | S19 |
| T23 | Error pages or logs disclose content, tokens or internals | I | Generic error pages in production. `filter_parameters` covers token, content and secret fields. Slice | S9 |
| T24 | Dev-only tooling reachable in production (Tidewave live evaluation) | E | `tidewave` is an `only: :dev` dependency and its plug is mounted only when the module is loaded. Slice | S20 |
| T25 | Vulnerable or tampered dependencies | T | Locked dependencies, `mix hex.audit` and `mix deps.audit` in CI, Dependabot, git dependencies pinned to tags. SBOM is bead `idavoll-ahp` | CI |

## 5. Security regression tests

Written with the feature that introduces the behaviour. IDs are referenced from section 4.

| ID | Test |
| --- | --- |
| S1 | For every read action and every MCP read tool, a non-member gets "not found" for a private asset and for an asset shared with another team |
| S2 | A non-owner member cannot update, share, make private or retire an asset through facade or MCP |
| S3 | Duplicate candidates never include assets invisible to the actor |
| S4 | A member who is not a maintainer cannot add anyone, including themselves, to a team |
| S5 | A disabled user's session and tokens, and a revoked or expired token, are rejected on the next request |
| S6 | OIDC callback rejects a wrong `state`, wrong `nonce`, wrong issuer or audience, and an absolute return URL |
| S7 | Booting with dev sign-in enabled under `:prod` configuration fails |
| S8 | State-changing requests without a CSRF token are rejected |
| S9 | Token secrets never appear in the database, logs or version rows |
| S10 | Requests above the rate limit on the MCP endpoint are rejected |
| S11 | A snippet, title and note containing `<script>` and an `onerror` attribute render escaped; a `javascript:` URL is rejected |
| S12 | External links render the destination host and `rel="noopener noreferrer"` |
| S13 | No code path evaluates submitted content (review checklist item, plus S11) |
| S14 | No HTTP client is called during registration (test with a client stub that fails if called) |
| S15 | MCP responses keep user-authored text in data fields, bounded in length, with control characters removed |
| S16 | A token without `manage` cannot call share or retire tools |
| S17 | `UPDATE` and `DELETE` on a version table fail at the database level |
| S18 | A failed action leaves no version row; a successful one leaves exactly one |
| S19 | Content over 64 KiB is rejected by validation and by the database |
| S20 | The production release does not contain Tidewave |
| S21 | After `redact`, the secret is absent from the revision and version rows, its hash is kept, and the redaction itself is recorded |
| S22 | A governance administrator cannot read private content through ordinary read actions, only through the audited governance action |
| S23 | Text that looks like a credential is rejected by `register`, `update_details` and `replace_content` unless `confirm_secret_risk` is set; the version row records field and pattern names, never the value; the scan is linear time |

## 6. Decisions needed

| ID | Question | Proposal |
| --- | --- | --- |
| TM-D1 | Human confirmation for consequential MCP operations (charter review D3) | Implemented (spec 0005, section 3): `share_asset` and `retire_asset` create a pending request with the requesting token; only the owner confirms or declines it on the asset page. Registration and edits need no confirmation |
| TM-D2 | Token defaults | Implemented (spec 0004): scopes `read`, `write`, `manage`; the form preselects `read` and `write`; expiry 30, 90 (default) or 365 days |
| TM-D3 | Rate limiting | Implemented for MCP (spec 0004): hand-written ETS fixed window, 120 requests per minute per token, per-address limits before authentication. Browser sign-in endpoints are not limited yet (bead idavoll-2be.14). Ceiling: per node |
| TM-D4 | Secret detection in snippets | Warn, never block, on a short list of common key patterns. Implemented in spec 0009 |
| TM-D5 | Governance administrators and private content | Proposed after owner feedback: metadata of all assets is visible to administrators, private content only through `view_content_as_governance` with a reason, recorded in history. Disclosed in the product |
| TM-D6 | MCP client compatibility (investigated: research 0001, ADR 0008 proposed) | Personal access tokens may not work with every assistant. Before the MCP feature, test the real clients the organisation uses (for example Claude Desktop, Claude Code, Cursor) against the endpoint, including how each one authenticates. If a client requires OAuth for remote MCP servers, ADR 0003 gets an amendment |

## 7. Residual risks

- **Prompt injection cannot be fully prevented.** Idavoll can label and bound user-authored content but cannot control how another assistant interprets it. Members are told that shared content is not reviewed.
- **Content is only as safe as its author.** Idavoll never runs it, but a colleague might. Ownership and history make that traceable, not impossible.
- **Governance administrators can read private content when they give a reason.** The action is recorded and disclosed in the product, but it relies on trust in administrators.
- **Database operators can bypass every in-app control,** including append-only triggers. Covered by operational controls and backups, outside the application.
- **Rate limiting is per node.** Acceptable for a single-organisation deployment (ADR 0002).

## 7a. OAuth authorisation server (spec 0008, ADR 0011)

| ID | Threat | Mitigation | Test |
|---|---|---|---|
| O1 | Redirect URI confusion sends a code to an attacker (`http://evil.example\@127.0.0.1/cb`, another loopback port) | URIs are validated at registration and compared by exact string at authorisation; backslash, userinfo, fragment, whitespace and control characters are refused | oauth_server_test |
| O2 | Refresh token for a grant that did not ask for `offline_access` | The protocol wrapper revokes and strips it | oauth_server_test |
| O3 | Code redeemed after the person disconnected the app | Disconnect deletes unexchanged codes; exchange re-checks consent | oauth_server_test |
| O4 | Refresh rotation or reuse revocation races a disconnect or a replay | Token requests, revocation, consent and disconnect hold one advisory lock per person; rotation and successor creation share a transaction, and the response is sent after the commit | oauth_server_test (outcome); interleaving not testable deterministically |
| O5 | Consent page used for framing or data exfiltration | Full browser CSP; only `form-action` also allows the validated redirect origin | oauth_server_test |
| O6 | Expired access token accepted through clock skew | Skew is zero | mcp_test |
| O7 | Open registration and token endpoints abused | Per-address rate limits | oauth_rate_limit_test |
| O8 | Secrets in logs | Codes, refresh tokens and client secrets are not logged by the application; refresh tokens are stored hashed. Ecto logs query parameters at debug level, and an authorisation code id is its row id. Production logs at info (no queries). Dev and test log at debug and must not be shared | none |

Residual risks:

- An access token stays valid for up to 15 minutes after disconnect.
- The consent redirect carrying a code is sent before its transaction commits (see ADR 0011); an early redemption fails safely.
- Rate limits key on the connection address. Behind a reverse proxy all clients share the proxy's limit until trusted-proxy address resolution exists (bead idavoll-2be.32, same caveat as the MCP limiter).
- OAuth data in Ecto debug query logs (bead idavoll-2be.31).
- Authorisation codes are row ids (UUIDv7), single use, ten minutes, and bound to PKCE. They are not hashed.
- Open dynamic registration lets anyone create client rows; the rate limit bounds it, consent per client is the control. Client names shown to people are untrusted and escaped.
- Query debug logs in development contain OAuth parameters; do not run production at debug level.
- If the deployment is exposed to the internet for hosted assistants, the OAuth endpoints are exposed with it (operator decision, ADR 0008).

## 8. Out of scope until the feature exists

File uploads and downloads (malware, content-type confusion, `Content-Disposition`), repository import and any server-side fetch (SSRF, credential handling), discovery integrations and Ravner or Backstage adapters (integration credential isolation, ingestion abuse), multi-organisation isolation, data retention and deletion requests. Each adds its section here before it ships.
