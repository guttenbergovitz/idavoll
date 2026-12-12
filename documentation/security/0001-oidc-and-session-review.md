# Security review 0001: OpenID Connect sign-in and session handling

## 1. Date, scope, method

- Date: 2026-12-10
- Reviewer: independent application security review (read-only, no code changed)
- Scope: `lib/idavoll/accounts/oidc_client.ex`, `lib/idavoll_web/controllers/oidc_controller.ex`, `lib/idavoll_web/controllers/session_controller.ex`, `lib/idavoll/accounts.ex`, `lib/idavoll/accounts/session_token.ex`, `lib/idavoll/accounts/user.ex`, `lib/idavoll_web/user_auth.ex`, `lib/idavoll_web/endpoint.ex`, `lib/idavoll_web/router.ex`, `config/config.exs`, `config/runtime.exs`, `config/prod.exs`, the listed tests, ADR 0003 and threat model T6 to T11 with tests S5 to S9.
- Standards: OpenID Connect Core 1.0 (3.1.3.7), RFC 7636, RFC 8725, RFC 7515/7519, OWASP session management guidance.
- Method: full read of the files, then `mix test test/idavoll/accounts test/idavoll_web/controllers` (29 tests, 0 failures), then a throwaway script in `/tmp/rev/exp.exs` that feeds malformed JWKS keys to `decode_and_validate_id_token/5` and tries return paths against `safe_return_to/1`.
- "Confirmed" means shown by reading the code or by the experiment. "Suspected" means the behaviour depends on a library or provider behaviour I did not exercise.

Overall: the signature verification and the core flow (state, nonce, PKCE, session renewal, token hashing) are sound. There is no Critical finding and no way to forge a token or fix a session that I could find. The most important issue is that auto-provisioning and the domain allowlist trust the `email` claim without `email_verified`, which matters most for the bootstrap administrator list.

## Status of findings (2026-12-11)

Fixed in branch `fix/review-p1` (spec 0001): F1, F4, F5, F7, F8, F9, F10, each with a regression test.

Fixed in branch `fix/oidc-hardening` (bead idavoll-2be.14), each with a test:

| ID | What changed |
|----|--------------|
| F2 | Discovery and signing keys are cached for 10 minutes (`Idavoll.Accounts.OidcCache`). A key id that is not in the cached set triggers one new fetch, at most once a minute. `/auth/oidc/login` and the callback allow 20 requests a minute per address (`:oidc_rate_limit`) and then answer 429. Not done: a cap on the size of the provider's responses (see the `ponytail:` note in `OidcClient`). |
| F3 | `OIDC_AUTO_PROVISION` defaults to off. Production refuses to boot when it is on and `OIDC_ALLOWED_DOMAINS` is empty. |
| F6 | A session unused for 12 hours ends, even if its 14 days have not passed. Using it renews the timer (written at most every 5 minutes). Signing in deletes sessions that are expired or idle. The cookie has a `max_age` of 14 days. |
| F11 | RSA keys under 2048 bits or with a public exponent under 65537 are refused. EC keys must have 32-byte coordinates. Both give `:invalid_signing_key`. |
| F12 | The session cookie is encrypted, so the browser cannot read `state`, `nonce` and the PKCE verifier. Existing sessions end once. |
| F13 | `force_ssl` no longer excludes `localhost` or `127.0.0.1`. The first change (0.8.0) only removed the explicit list, so Plug.SSL fell back to its default, which excludes both; since 0.11.0 `exclude: []` is set explicitly and a test checks the redirect. The proxy requirements are in `documentation/security/deployment-hardening.md`. |
| F14 | Users store the issuer with the subject, unique together. A subject without an issuer (stored earlier) gets the configured issuer at the next sign-in, or at migration time when `OIDC_ISSUER` is set. The same subject from another issuer is a different identity. |

Open (informational): none from this review. The email of a user is still not refreshed from later tokens, and `email_verified` must still be the boolean `true` (F14, both fail closed).

## 2. Summary table

| ID | Finding | Severity | Confidence | Location |
|----|---------|----------|------------|----------|
| F1 | Auto-provisioning, domain allowlist and bootstrap admin role ignore `email_verified` | High | Confirmed by reading | `accounts.ex:131-137`, `accounts.ex:99`, `accounts.ex:147-156` |
| F2 | Unauthenticated login and callback trigger uncached outbound HTTP calls, no rate limit | Medium | Confirmed by reading | `oidc_client.ex:25-42`, `oidc_client.ex:185-200`, `router.ex:38,47` |
| F3 | Open-by-default configuration: empty domain allowlist and `auto_provision` defaults to true | Low | Confirmed by reading | `runtime.exs:34-38` |
| F4 | Discovery document is trusted without binding to the configured issuer; redirects followed with the client secret in the body; no https check | Low | Confirmed (issuer binding), suspected (redirect behaviour) | `oidc_client.ex:25-42`, `oidc_client.ex:128`, `oidc_client.ex:138-155` |
| F5 | Open LiveView sockets are not re-checked after expiry or disabling, and `disconnect_user/1` has no caller | Low | Confirmed by reading | `user_auth.ex:80-82`, `user_auth.ex:134-141` |
| F6 | Session lifetime: fixed 14 days, no idle timeout, expired tokens never purged, no cookie `max_age` | Low | Confirmed by reading | `session_token.ex:12`, `endpoint.ex:7-14` |
| F7 | Malformed JWKS key material raises instead of returning an error (500, fails closed) | Low | Confirmed by experiment | `oidc_client.ex:225-245` |
| F8 | `nbf` and `iat` ignored, `crit` header not rejected, `azp` not checked for a single audience, no clock skew allowance | Low | Confirmed by reading | `oidc_client.ex:171-180`, `oidc_client.ex:251-272` |
| F9 | `safe_return_to/1` lets a tab character through (`/\t/evil.com`) | Low | Confirmed by experiment, not reachable today | `user_auth.ex:88-92` |
| F10 | Failure logging includes attacker-controlled text and whole changesets (PII); `code` and `state` not in `filter_parameters` | Low | Confirmed by reading | `oidc_controller.ex:49,53`, `accounts.ex:131-137` |
| F11 | No minimum RSA key size and no `x`/`y` length check | Informational | Confirmed by reading | `oidc_client.ex:225-245` |
| F12 | `state`, `nonce` and PKCE verifier live in a signed, readable cookie and can be replayed from an old cookie | Informational | Confirmed by reading | `oidc_controller.ex:15-17`, `endpoint.ex:7-14` |
| F13 | `force_ssl` excludes host `localhost` and trusts `X-Forwarded-Proto` from any peer | Informational | Confirmed by reading | `prod.exs:13-20` |
| F14 | Identity data model: `sub` stored without `iss`, email never refreshed, `email_verified` must be the boolean `true` | Informational | Confirmed by reading | `accounts.ex:104-126`, `user.ex:18` |

## 3. Findings

### F1 (High): `email_verified` is only checked when linking, not when provisioning

What is wrong. `link_or_provision/5` requires `email_verified == true` only for the branch that links an existing user without a subject. The branch that creates a new user, the domain allowlist check and the bootstrap administrator assignment all use the `email` claim without looking at `email_verified`.

Why it matters. Providers differ. Some let a user set an unverified email (Microsoft Entra's `email` claim is the well-known example), and many multi-tenant or self-registration providers issue tokens for addresses nobody has proved. Attack: with `OIDC_AUTO_PROVISION` true (the default), an attacker who can obtain a token with `email=admin@corp.example` and no verification signs in as a new user. If that address is listed in `IDAVOLL_BOOTSTRAP_ADMINS` and the real admin has not signed in yet, the attacker is created with `role: :governance_admin`. The same unverified claim satisfies `allowed_domains`, so the domain allowlist can be bypassed. A squatted address also blocks the real person later with `:email_linked_to_other_subject`.

Evidence.

```elixir
# accounts.ex:99-100
not domain_allowed?(email, config.allowed_domains) -> {:error, :domain_not_allowed}
true -> find_or_link_oidc_user(subject, email, claims, config)
# accounts.ex:131-137
defp link_or_provision(nil, subject, email, claims, %{auto_provision: true}) do
  create_user(%{email: email, display_name: claims["name"] || ..., oidc_subject: subject})
# accounts.ex:147-151
role = if attrs.email in Application.get_env(:idavoll, :bootstrap_admins, []), do: :governance_admin, ...
```

Recommended fix. Require `claims["email_verified"] == true` before the domain check passes, before provisioning and before granting a bootstrap role. Make it configurable only as an explicit opt-out for providers that never send the claim (for example `OIDC_REQUIRE_EMAIL_VERIFIED`, default true). Consider granting the bootstrap role only after a verified email.

Test. In `accounts_test.exs`: with an empty database, `authenticate_oidc_claims(%{"sub" => "s", "email" => "admin@x.test"}, config)` and `"email_verified" => false` must return `{:error, :email_not_verified}` and create no user, with `bootstrap_admins: ["admin@x.test"]` set. A second case: unverified email at an allowed domain is rejected.

### F2 (Medium): outbound calls driven by anonymous requests, no cache, no rate limit

What is wrong. Every `GET /auth/oidc/login` fetches the discovery document. Every callback fetches discovery again, posts to the token endpoint and fetches the JWKS. The login route is open to anyone who is not signed in. The callback route does a discovery fetch only after the state check passes, so it is less exposed, but login is not. There is no rate limit, cache or concurrency cap. `receive_timeout: 8_000` is an idle timeout per read, not a total deadline, and there is no response size limit.

Why it matters. A loop of anonymous requests turns the server into a request amplifier against the identity provider, can get the server's IP throttled by that provider (which stops sign-in for everyone), and ties up Bandit processes for up to the timeout each. Threat model T11 plans rate limiting only for MCP and token checks.

Evidence. `oidc_client.ex:25-42` (`discover/2` called from `build_authorization_request/2`), `oidc_client.ex:185-200` (JWKS per login, acknowledged by the `ponytail:` comment at line 168), `router.ex:47` (login route).

Recommended fix. Cache discovery and JWKS per issuer with a TTL (for example 10 minutes in `:persistent_term` or an ETS table), refetching JWKS once on unknown `kid` with a minimum interval. Add a per-IP rate limit on `/auth/oidc/login` and the callback. Add a total-time cap (`receive_timeout` plus a `Task` deadline) and a body size limit.

Test. A controller test that stubs the discovery endpoint with a counter, calls login 20 times and asserts at most one upstream discovery fetch; a second test that the 11th login request in a minute from one IP gets 429.

### F3 (Low): open-by-default configuration

What is wrong. With no `OIDC_ALLOWED_DOMAINS`, every address passes. `OIDC_AUTO_PROVISION` defaults to `true`. Against a public provider (Google, a multi-tenant Entra app), anyone with an account becomes an Idavoll member and can read the team list.

Evidence. `runtime.exs:34-38`: `System.get_env("OIDC_ALLOWED_DOMAINS", "") ... auto_provision: System.get_env("OIDC_AUTO_PROVISION", "true") in ~w(true 1)`.

Recommended fix. Default `auto_provision` to false, or refuse to boot in `:prod` when auto-provisioning is on and the allowlist is empty. Document the choice in ADR 0003.

Test. A config test: `:prod` runtime config with the issuer set, no allowlist and default provisioning raises or disables provisioning.

### F4 (Low): discovery trusted as fetched

What is wrong. Three small gaps, all requiring a compromised or misconfigured provider or network path, so the severity is Low.

1. Discovery 4.3 and Core 3.1.3.7 step 2: the `issuer` in the document must equal the configured issuer. The code compares the token `iss` to `discovery_doc["issuer"]` (line 128) and never compares that value to `config.issuer`.
2. `token_endpoint`, `jwks_uri` and `authorization_endpoint` are used as given. They need not be https or on the issuer's origin. The `client_secret` is posted to whatever `token_endpoint` says.
3. Req 0.7.5 follows redirects by default (suspected, not exercised). A 307 or 308 on the token POST would resend the form, including `code`, `code_verifier` and `client_secret`, to the redirect target. `OIDC_ISSUER` is also not required to be https.

Recommended fix. After discovery, require `doc["issuer"] == config.issuer` (modulo no trailing-slash normalisation) and `https` on all endpoints in `:prod`. Pass `redirect: false` on all three requests. Validate `OIDC_ISSUER` as https at boot.

Test. `oidc_client_test.exs`: a discovery stub returning a different `issuer` makes `build_authorization_request/2` return an error. A token endpoint stub returning 307 results in `{:error, _}` and no second request.

### F5 (Low): long-lived LiveViews are not re-validated

What is wrong. `mount_current_scope/2` runs once at mount (`assign_new`). A connected LiveView keeps its scope until it disconnects. Logout broadcasts `disconnect`, and `disconnect_user/1` exists for disabling, but nothing calls it and no disable action exists yet. Session expiry never disconnects sockets.

Why it matters. After an administrator disables a user, their open page keeps acting as that user until it reconnects. T6 says state is re-read "on every LiveView mount", which is true, but S5 covers HTTP only.

Evidence. `user_auth.ex:80-82` (`disconnect_user/1`), `user_auth.ex:134-141`; `grep -rn disconnect_user lib` finds only the definition.

Recommended fix. Call `disconnect_user/1` and `Accounts.delete_all_session_tokens/1` in the future disable action. Optionally re-check the token on each `handle_event` through an `attach_hook`, or set a socket timeout equal to the token expiry.

Test. A LiveView test that mounts `/teams`, disables the user, calls the disable action and asserts the LiveView process terminates (`assert_receive {:DOWN, ...}`).

### F6 (Low): session lifetime

What is wrong. The server-side token lasts a fixed 14 days from login with no idle timeout or sliding renewal, and the cookie has no `max_age` (browser-session cookie, which many browsers restore). Expired rows are never deleted. OWASP recommends idle and absolute timeouts proportionate to risk.

Evidence. `session_token.ex:12` (`@validity_days 14`), `endpoint.ex:7-14` (no `max_age`), no purge code (Oban is not yet in the project).

Recommended fix. Choose an idle timeout (for example 12 hours via a `last_seen_at` column) and an absolute timeout (14 days). Add a periodic `delete_all` of expired tokens when the first job runner exists.

Test. `accounts_test.exs`: a token whose `last_seen_at` is older than the idle limit returns nil from `get_user_by_session_token/1`.

### F7 (Low): malformed JWK raises

What is wrong. The experiment showed that an EC key with wrong-length or off-curve `x`/`y` raises `ErlangError {:badarg, ... "Couldn't get ECDSA public key"}`, and an RSA key whose `n` is a number raises `FunctionClauseError` in `Base.url_decode64/2`. The request ends in a 500. This fails closed and needs a hostile or broken JWKS, so the impact is a poor error and noisy logs.

Evidence. `oidc_client.ex:225-245`; script output in `/tmp/rev/exp.exs`: `ES256 short x/y: {:RAISED, "Erlang error: {:badarg, ... Couldn't get ECDSA public key"}`.

Recommended fix. Guard `is_binary` on all JWK fields, require `byte_size(x) == 32 and byte_size(y) == 32`, and wrap `:crypto.verify` in `try/rescue ErlangError -> false`.

Test. `oidc_client_test.exs`: a JWKS with an EC key whose `x` is one byte yields `{:error, :invalid_signature}`, not an exception.

### F8 (Low): claim validation gaps against Core 3.1.3.7 and RFC 7519/7515

What is wrong.

- `nbf` is ignored. RFC 7519 4.1.5 says a token before `nbf` must not be accepted. ID tokens rarely carry `nbf`, so impact is small.
- `iat` is not required or bounded. Core allows a client to reject tokens that are too old. The nonce already limits replay, so this is defence in depth.
- `exp` is compared with `>=` and no skew. An IdP clock that runs ahead rejects valid tokens; this is a reliability matter and fails closed.
- A float `exp` (valid NumericDate) is rejected, which is also fail-closed.
- `azp` is only checked when there are several audiences. Core says if `azp` is present it should be verified.
- A `crit` header is not rejected (RFC 7515 4.1.11 requires rejecting unknown critical parameters). `jku`, `jwk` and `x5u` are correctly ignored.

Evidence. `oidc_client.ex:251-272` and `oidc_client.ex:171-180`.

Recommended fix. Reject tokens with `crit`, reject `nbf > now + 60`, accept `exp >= now - 60`, require integer-or-float `iat` and reject if `iat` is more than a few minutes in the future, and check `azp == client_id` whenever `azp` is present.

Test. `oidc_client_test.exs`: tokens with `azp` set to another client and a single `aud`, with `nbf` one hour ahead, and with `"crit" => ["x"]` each return an error.

### F9 (Low): control characters in `safe_return_to/1`

What is wrong. The function rejects `//`, `/\`, backslashes, CR and LF but not the tab. Browsers strip tabs and newlines inside URLs, so a Location of `/<TAB>/evil.com` is read as `//evil.com`. Experiment: `safe_return_to("/\t/evil.com")` returns `"/\t/evil.com"`.

Why it is Low. The only writer is `maybe_store_return_to/1`, which stores `current_path(conn)` (the raw, still percent-encoded request path), and a literal tab cannot appear in a request line. I found no route by which a user chooses the value. This is defence in depth.

Evidence. `user_auth.ex:88-92`.

Recommended fix. Reject any byte below 0x20 and DEL, or use `String.match?(path, ~r/\A\/(?![\/\\])[^\x00-\x20\x7f\\]*\z/)`.

Test. `session_controller_test.exs` or a unit test: `safe_return_to("/\t/evil.com") == "/teams"`.

### F10 (Low): logging

What is wrong.

- `callback/2` fallback logs `inspect({:provider_error, params["error"]})`. `error` is attacker-controlled and unbounded (this is a GET with no state check), so an attacker can write arbitrarily long text to the log. `inspect` escapes control characters, so injection of new log lines is not possible.
- When provisioning fails, `create_user/1` returns `{:error, changeset}` and `fail/2` logs `inspect(reason)`, which contains the email, display name and subject (personal data).
- There is no `filter_parameters` configuration. At the default `info` level in production, Phoenix does not log params, but any debug or error report would show `code` and `state`.

Evidence. `oidc_controller.ex:49,53`; `accounts.ex:131-137`; no `filter_parameters` in `config/`.

Recommended fix. Truncate and allow-list `error` (`access_denied`, `login_required` and so on), map changeset errors to an atom such as `:invalid_user_data` before logging, and set `config :phoenix, :filter_parameters, ["password", "code", "state", "client_secret", "id_token", "token"]`.

Test. A controller test that `GET /auth/oidc/callback?error=<10 KB>` logs fewer than 200 characters (`ExUnit.CaptureLog`).

### F11 (Informational): key strength checks

RS256 accepts any modulus size and exponent. Keys come from the configured provider over TLS, so this is low value. Add a minimum of 2048 bits for `n` and reject `e` below 65537 for defence in depth (RFC 8725 3.5). The experiment confirmed a 512-bit key is selected and used (`oidc_client.ex:225-232`).

### F12 (Informational): `state`, `nonce` and verifier in a signed cookie

The session cookie is signed, not encrypted (`endpoint.ex:4-6`). The client can read the stored `oidc_state`, `oidc_nonce` and `oidc_verifier`. The cookie is HttpOnly by Plug default, so only the user, a local process or a browser extension can read it. PKCE protects against interception of the code in transit, and an attacker who can read the cookie already holds the session. Because the store is a cookie, an old cookie also re-presents the same values after the callback has deleted them from the new cookie. The authorisation code is single use at the provider, which limits replay. Optional hardening: set `encryption_salt` on the session options.

### F13 (Informational): `force_ssl` details

`prod.exs:13-20` excludes hosts `localhost` and `127.0.0.1` from the redirect, matched against the request `Host` header, and rewrites the scheme from `X-Forwarded-Proto`. In production this means a plain-HTTP request with `Host: localhost` is not redirected, and an exposed (not proxied) deployment lets a client claim `https`. Session cookies still carry `Secure`, so the practical effect is small. Remove the `exclude` in `:prod` if no health check needs it, and strip `X-Forwarded-Proto` at the proxy.

### F14 (Informational): identity model

- `oidc_subject` is unique alone. `sub` is unique only per issuer. With one configured issuer this is correct. If the issuer is changed, equal subjects from the new provider would match old accounts. Store the issuer with the subject or reset subjects on change.
- The stored email is never refreshed from later tokens. That is the safe choice (matching is by `sub`), but the email in the database can go stale.
- `email_verified` must be the boolean `true`. Some providers send the string `"true"`. This fails closed (sign-in refused for linking), so it is an availability issue only.
- `display_name` from the `name` claim is stored and later rendered. HEEx escapes it. It is capped at 200 characters by the changeset.

## 4. Checked and fine

- Algorithm confusion: only `RS256` and `ES256` are accepted from the header; `none` and HS* are rejected before any key lookup (`oidc_client.ex:17,171-183`). The key type is derived from the algorithm (`kty` RSA for RS256, EC for ES256), so an HMAC-with-public-key attack does not apply. Test coverage exists (`oidc_client_test.exs:64`).
- Key selection: filters on `kty`, `use` (nil or `sig`), `alg` (nil or matching) and `kid`. More than one match returns `:ambiguous_signing_key` rather than trying keys. `jku`, `jwk` and `x5u` headers are ignored.
- ES256: signature length is checked to be exactly 64 bytes and converted from raw `r || s` to DER; curve is pinned to `P-256`. Signature is computed over the original header and payload text, so base64 malleability does not affect claims.
- Strict base64url without padding, three segments, JSON objects only, and failures map to `:invalid_id_token`.
- Claims: `iss` against the discovery issuer, `aud` as string or list, `azp` for multiple audiences, integer `exp`, and `nonce`. A missing expected issuer or nonce fails closed (`oidc_client.ex:249-272`, test at `oidc_client_test.exs:118`).
- PKCE: S256 only, 32 random bytes for the verifier (43 characters, within RFC 7636 4.1), 24 random bytes for `state` and `nonce`, all from `:crypto.strong_rand_bytes`.
- State: stored in the session, compared with `Plug.Crypto.secure_compare/2`, and `state`, `nonce` and verifier are deleted before the exchange so a failure cannot be retried with the same values. A callback without a started login is rejected (`oidc_controller_test.exs:131`). The state check happens before any outbound call (`oidc_controller_test.exs:93`).
- CSRF on the callback: login CSRF is prevented by `state` bound to the session cookie. `SameSite=Lax` still sends the cookie on the top-level GET from the provider. Sign-out is `DELETE` behind `protect_from_forgery`.
- Redirect URI: built from the endpoint's configured host, not the request `Host` header (`oidc_controller.ex:60`).
- Session fixation: `log_in_user/2` clears the session, sets `renew: true` and deletes the CSRF token before storing the new token (`user_auth.ex:57-66,96-102`). Logout does the same and removes the server-side token.
- Session token: 32 random bytes, only the SHA-256 is stored, lookup requires `expires_at > now` and `status == :active`. A disabled user's HTTP session stops at the next request (`session_token.ex`, tests S5).
- Disabled users: refused on the subject path, the email path and the dev path (`accounts.ex:73-75,106-110,117-118`).
- Account linking: an existing user without a subject links only with `email_verified == true`; a user already bound to another subject is refused (`accounts.ex:120-129`). Email is normalised on both sides.
- Domain allowlist: exact match on the part after the last `@`. The changeset format check rejects a second `@`, so `a@evil.test@allowed.test` cannot be provisioned.
- Dev sign-in: gated by config, application refuses to boot with it on in `:prod` (`accounts.ex:57-65`), and the controller returns 404 when disabled. The route is still mounted in production but inert.
- Open redirect: `safe_return_to/1` blocks absolute URLs, `//`, `/\` and backslashes (apart from F9). The OIDC authorisation redirect is `redirect(external:)` to the provider's own `authorization_endpoint` only.
- Error handling: every failure in the callback ends in `fail/2` or an exception (500). No path signs the user in on error; the `with` in `callback/2` has no catch-all that continues.
- Cookie flags: `Secure` comes from `compile_env(:secure_cookies)`, true in `prod.exs`; HttpOnly is the Plug default; `SameSite=Lax`; HSTS from `force_ssl`. The CSP forbids inline scripts.
- Secrets in logs: token exchange failures log only the status code (`oidc_client.ex:149`); the client secret is read at runtime from the environment and is not in the repository.
- Existing tests: `mix test test/idavoll/accounts test/idavoll_web/controllers` passed (29 tests, 0 failures).
