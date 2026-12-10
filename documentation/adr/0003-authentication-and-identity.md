# ADR 0003: Authentication and identity

- Status: accepted
- Date: 2026-12-10
- Decision owner: Krzysztof Krzyś (charter review D6)

## Context

Every asset needs an authenticated owner (first slice, step 2). Target organisations already have an identity provider. Building a password product would add risk and work that does not test the adoption hypothesis. MCP and future API clients act on behalf of a person and need credentials that are not a browser session.

## Decision

1. Production sign-in uses OpenID Connect against the organisation's identity provider. Idavoll stores the provider subject and email. It does not store passwords in production.
2. A local sign-in exists for development and tests only. It is disabled outside `:dev` and `:test` by configuration, and the application refuses to start in `:prod` if it is enabled.
3. MCP and API clients use personal access tokens issued to a signed-in person. Tokens are stored hashed, are scoped, can expire and can be revoked. Every action records the person behind the token and the channel used.
4. Authorisation is decided server-side in the domain services, never only in the UI. Roles in the first slice: member and governance administrator.

## Consequences

- No password reset, lockout or breach handling to build for production.
- An identity provider is required in production. This is a prerequisite for adopters.
- The OIDC client library is chosen in the implementation branch, with its own justification. Open: whether to map identity-provider groups to Idavoll teams. First slice manages teams inside Idavoll.
