# ADR 0011: OAuth 2.1 authorisation server for MCP built on `ash_authentication_oauth2_server`

- Status: accepted (owner, 2026-12-11)
- Date: 2026-12-11
- Bead: `idavoll-2be.15`
- Spec: `documentation/specifications/0008-oauth-for-mcp.md`
- Amends: ADR 0008 point 1 (no OAuth metadata) and point 2 (this ADR chooses how step 2 is built); ADR 0006 (one narrow exception to "user stays on plain Ecto")

## Context

ADR 0008 step 2 makes Idavoll an OAuth 2.1 authorisation server so that Claude Desktop and claude.ai can connect per person. The owner's priority is use by non-technical staff. We compared three ways to build it:

- **Own minimal server on `access_tokens`:** one token system, no new dependency, but we write and maintain PKCE, code exchange and refresh rotation ourselves.
- **`ash_authentication_oauth2_server` (version 0.5, MIT, by the Ash team):** OAuth 2.1 with PKCE only, dynamic client registration, refresh rotation with reuse detection, RFC 8414/9728/9207/8707 metadata, consent screen. Built for MCP and claude.ai.
- **Boruta:** mature, but brings its own user and token model and has no MCP awareness.

## Decision

1. Use `ash_authentication_oauth2_server`. It brings `ash_authentication` as a dependency (prerelease `~> 5.0-rc`); we use only the OAuth server, not its sign-in strategies.
2. The `phx.gen.auth` user stays plain Ecto. A **read-only Ash resource over the existing `users` table** (no actions besides `read`, no policies that grant access to anyone but the OAuth server) satisfies the package's `user_resource` requirement. Sign-in and consent keep using the existing OIDC session.
3. OAuth access tokens are short-lived JWTs (15 minutes), refresh tokens last 30 days and rotate with reuse detection. Revoking a consent blocks refresh; an issued access token lives out its 15 minutes.
4. `McpAuth` accepts both token kinds: personal access tokens (`idv_…`, hashed lookup) and OAuth JWTs. For a JWT it verifies the signature, audience and expiry, then loads **our own `Accounts.User`** from `sub` and sets it as Ash actor, so policies and `Scope` stay unchanged. The package's `BearerPlug` and its Ash actor are not used.
5. Scopes are `read`, `write`, `manage` plus `offline_access`, the same names as personal access tokens, enforced by the same `TokenScope` check.
6. Dynamic client registration is open; the user's consent per client is the control. Client ID Metadata Documents stay off.
7. Unauthenticated MCP requests now answer 401 with `WWW-Authenticate: Bearer realm="idavoll", resource_metadata="…"`. This replaces the "no OAuth metadata" stance of ADR 0008 point 1.

## Considered options

See Context. We rejected the own server because writing protocol code ourselves is the highest security risk and the package already implements it with reuse detection and the RFCs MCP clients need. We rejected Boruta because it duplicates user and token models without MCP support.

## Consequences

- Two token kinds exist: personal access tokens (listed, revocable at once) and OAuth tokens (access JWT expires within 15 minutes after consent revocation). Governance sees both kinds under "connected apps" and tokens.
- We depend on a version 0.x package and a release-candidate `ash_authentication`. Pin versions in `mix.lock`, read each upgrade's changelog, and keep our own tests for PKCE, redirect URI, reuse detection and audience so a regression is caught.
- The read-only `users` resource is a deliberate stop-line exception: it must never gain write actions. A test asserts that.
- Exposure to Anthropic's cloud stays an operator decision (ADR 0008 point 3); the installation guide says so.
- Revisit if the package is abandoned, or if immediate revocation of access tokens becomes a requirement (check a revocation list per request).

## Implementation notes

- The package starts a refresh chain for every client that registered the `refresh_token` grant, whatever the scope. `IdavollWeb.OAuthProtocol` wraps the protocol router and removes a refresh token that was not asked for with `offline_access`. It also serialises token requests, revocation, consent and disconnect per person with a transaction-scoped advisory lock, and re-checks at code exchange that the current consent covers the code's scope. It calls the package's token functions itself, so the response is sent only after the transaction committed.
- Redirect URIs are compared exactly, port included, which is stricter than the package (loopback ports may differ there). See spec 0008, point 1.8.
- Only the consent redirect (which carries the code) is sent before its transaction commits; the client needs a browser round trip before it can redeem the code, and an early attempt fails safely with `invalid_grant`.
