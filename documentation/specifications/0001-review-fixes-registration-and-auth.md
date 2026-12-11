# Spec 0001: Review fixes for registration and sign-in

- Status: done (branch fix/review-p1)
- Beads: idavoll-2be.9, idavoll-2be.10, idavoll-2be.11, idavoll-2be.12
- Sources: owner review of commit a098e2f; `../security/0001-oidc-and-session-review.md`

## 1. Explicit source representation (idavoll-2be.9, ADR 0007)

Acceptance criteria:

1. `register` requires `source_kind`. Registering a snippet through the MCP channel stores revision 1 with the content.
2. Content with `source_kind` other than `inline_text` is rejected with an error on `content`.
3. `inline_text` without content and `external_url` without a URL are rejected.
4. A registration through the MCP channel is recorded with `registered_via: mcp`, even if the client sends another value.
5. The web form still registers all three modes unchanged for the user.

## 2. Idempotency under concurrency (idavoll-2be.10, invariant I11)

Acceptance criteria:

1. Several requests with the same user and key, started at the same time against a real (non-sandboxed) connection, produce exactly one asset. Every request returns that asset, none returns an error.
2. Implementation: a transaction-scoped advisory lock on the pair (user id, key) before the key lookup.

## 3. Ending sessions in open LiveViews (idavoll-2be.11, threat model T6, review F5)

Acceptance criteria:

1. Disabling a user deletes all their session tokens and disconnects their open LiveViews.
2. Signing out, or deleting a user's sessions, disconnects their open LiveViews.
3. An open authenticated LiveView re-checks its session token periodically (every 60 seconds) and redirects to sign-in when the token is gone, expired or the user is disabled.

## 4. OIDC review findings (idavoll-2be.12)

Fixed in this change:

| Finding | Fix | Acceptance criterion |
| --- | --- | --- |
| F1 High | New users are provisioned, and bootstrap administrator rights granted, only when the provider vouches for the email: `email_verified: true`, or `OIDC_TRUST_EMAIL=true` for providers that issue only organisation-managed emails and omit the claim (for example Microsoft Entra ID). The domain allowlist only trusts a vouched email | Unverified email cannot provision an account, pass the allowlist or become an administrator |
| F4 Low | The discovery `issuer` must equal the configured issuer. Discovery, token and JWKS endpoints must use https (http allowed only for localhost). Redirects are not followed | Mismatched issuer, http endpoint or redirect fail the sign-in |
| F7 Low | A malformed JWK returns `{:error, :invalid_signing_key}` instead of raising | Test with a broken key returns the error |
| F8 Low | `nbf` and `iat` are checked with 60 seconds of clock skew. Tokens with a `crit` header are rejected | Tests for future `nbf`, future `iat` and `crit` |
| F9 Low | `safe_return_to/1` rejects any control character | `/\t/evil.example` falls back to the default page |
| F10 Low | `code` and `state` are filtered from logs. Provider error text is not logged verbatim. Changesets are not logged | Log lines contain only a reason atom |

Deferred to idavoll-2be.14, since fixed (see `documentation/security/0001-oidc-and-session-review.md`): F2 (rate limiting and caching of discovery and JWKS, threat model TM-D3), F3 (defaults), F6 (idle timeout and purge of expired sessions), F11 (minimum RSA key size), F12 (state cookie replay window), F13 (`force_ssl` settings for the deployment), F14 (issuer stored with the subject; the email is still not refreshed).
