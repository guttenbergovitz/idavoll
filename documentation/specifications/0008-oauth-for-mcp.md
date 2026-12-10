# Spec 0008: OAuth 2.1 sign-in for MCP clients

- Status: implemented
- Source: ADR 0008 step 2, ADR 0011; research 0001; threat model TM-D2, TM-D6
- Bead: idavoll-2be.15

## Scope

In: an OAuth 2.1 authorisation server so that Claude Desktop, claude.ai, Claude Code and Codex connect to `/mcp` as one person, with consent per client and a list of connected apps.
Out: Client ID Metadata Documents, immediate revocation of an issued access token, OAuth for the REST API, making a deployment reachable from the internet (operator decision).

## 1. Endpoints

Acceptance criteria:

1. `GET /.well-known/oauth-protected-resource` and the path-suffixed form for `/mcp` return resource metadata naming the authorisation server and the scopes `read`, `write`, `manage`.
2. `GET /.well-known/oauth-authorization-server` (and `openid-configuration`) returns metadata with `authorization_endpoint`, `token_endpoint`, `registration_endpoint`, `code_challenge_methods_supported: ["S256"]`, `grant_types_supported` with `authorization_code` and `refresh_token`, `scopes_supported` including `offline_access`.
3. `POST /oauth/register` registers a public client (no secret required) with exact redirect URIs. Redirect URIs must be `https`, or `http` on loopback for native clients, and must not contain fragments.
4. `GET /oauth/authorize` needs PKCE S256. A user without a session is sent to the existing sign-in and returns to the same request afterwards. A consent screen names the client, the redirect host and the scopes, and offers Approve and Deny. Consent is remembered per client and scope; a request for more scopes asks again.
5. `POST /oauth/token` exchanges a single-use code (10 minutes) for an access token (15 minutes) and, when `offline_access` was granted, a refresh token (30 days). Refresh tokens rotate; presenting an already used refresh token revokes the whole token family.
6. `POST /oauth/revoke` revokes a refresh token.
7. Access tokens are bound to the MCP resource (`aud`). A token for another audience is rejected on `/mcp`.

Behaviour decided in review (all tested in `test/idavoll_web/oauth_server_test.exs`):

8. **Redirect URIs match exactly**, as strings, port included. The package would accept another loopback port (RFC 8252); we do not, because a "same host" comparison over parsed URIs is unsafe. Registration and authorisation also refuse URIs with a backslash, userinfo, fragment, whitespace or control characters. A native client that registers without a port and then presents one must register the exact URI it will use. Accepted behaviour.
9. A refresh token is issued only when the grant includes `offline_access`. The package issues one to every client that registered the `refresh_token` grant, so `IdavollWeb.OAuthProtocol` revokes and removes an unrequested one before the response leaves.
10. Token requests, revocation, consent (code issuance) and disconnect each run in a transaction holding one per-person advisory lock. Token and revoke responses are sent after the commit; a server error rolls back, so no token leaves that the database does not hold. A disconnect removes the consent, unexchanged authorisation codes and refresh tokens; a code exchange re-checks that the current consent covers the code's scope.
11. The consent page keeps the full browser content security policy; only `form-action` also allows the origin of the validated redirect URI.
12. Access tokens are checked with zero clock skew.
13. `/oauth/register` and `/oauth/token` are rate limited per address (`:oauth_rate_limits`, default 20 and 120 per minute; test: `test/idavoll_web/oauth_rate_limit_test.exs`).
14. `/oauth/*` is not behind a router authentication pipeline, as clients call it without a session; the consent routes are behind sign-in and the `OAuthActor` plug.

Deviations: `pending_actions.token_id` has a foreign key to personal access tokens, so OAuth requests carry `token_id: nil` and identify themselves by `oauth_jti` and `oauth_client_id` in the audit context.

Tests: `test/idavoll_web/oauth_server_test.exs`, `test/idavoll_web/oauth_rate_limit_test.exs`, `test/idavoll_web/mcp/mcp_test.exs` (OAuth access tokens), `test/idavoll/accounts/oauth_server_test.exs`, `test/idavoll/accounts/connected_apps_test.exs`, `test/idavoll_web/live/tokens_live_test.exs`.

## 2. MCP authentication

1. `McpAuth` accepts `Bearer idv_…` as before, and a JWT access token otherwise.
2. For a JWT: valid signature, `exp`, `aud`; `sub` must resolve to an existing user who is not disabled. That user becomes the Ash actor; the granted scopes go into the context as `token_scopes`, so `TokenScope` works unchanged. The audit channel records `mcp` as for personal access tokens, and the context carries the OAuth client id.
3. A missing or invalid token gets 401 with `WWW-Authenticate: Bearer realm="idavoll", resource_metadata="<PRM url>"`. Rate limits (per address, per token) apply to both token kinds.
4. A governance admin whose role is removed loses governance actions at once, because policies read the user on each request.

## 3. Connected apps

1. The tokens page (`/tokens`) gets a section "Connected apps" listing the clients the signed-in user consented to: name, scopes, granted at, last refresh.
2. "Disconnect" removes the consent and revokes the client's refresh tokens for this user. It takes effect for refresh at once; an issued access token expires within 15 minutes. The page says so.
3. Governance sees connected apps per user later; out of scope here.

## 4. Data and secrets

1. New resources from the package (client, authorisation code, refresh token, consent) in the Accounts domain, with explicit migrations and database constraints, following the package scaffold, reviewed by hand.
2. A **read-only** Ash resource `Idavoll.Accounts.OAuthUser` over `users` (`read` only). A test asserts it has no other actions.
3. The JWT signing secret and the issuer URL come from runtime configuration. The signing secret is never in the repository, is at least 32 bytes, and the application refuses to boot in production without it.
4. Codes, refresh tokens and registration data never appear in logs. Client names and redirect URIs shown to the user are escaped and treated as untrusted.

## 5. Tests that must exist

1. Metadata documents are served and consistent with the configured issuer.
2. Full flow with PKCE: register, authorise with consent, token, call `/mcp` as that user; scopes limit actions (a `read` token cannot call `register_asset`).
3. Wrong `code_verifier`, reused code, expired code, mismatched redirect URI, missing PKCE, `plain` method: all rejected.
4. Refresh rotation works; reusing an old refresh token revokes the family.
5. A token with another audience, an expired token and a token for a deleted user are rejected with 401 and the challenge header.
6. Disconnecting an app blocks the next refresh.
7. The read-only `users` resource exposes only `read`.
8. Personal access tokens keep working unchanged.

## 6. Documentation

Threat model section "OAuth authorisation server" (new threats, mitigations, residual risk), installation note on exposure and secrets, CHANGELOG line, research 0001 follow-up with a real Claude Desktop or claude.ai check once a reachable deployment exists.
