# ADR 0008: MCP authentication in two steps

- Status: accepted (owner, 2026-12-10); superseded in part by ADR 0011 (step 2, OAuth, is built there)
- Date: 2026-12-10
- Evidence: `../research/0001-mcp-client-compatibility.md`
- Amends: ADR 0003, point 3

## Context

ADR 0003 planned personal access tokens for MCP. The spike confirmed that developer CLIs accept a static bearer token, but Claude Desktop and claude.ai give per-person identity only through OAuth, and connect from Anthropic's cloud.

## Decision

1. **First MCP release:** personal access tokens in `Authorization: Bearer`, scoped `read`, `write`, `manage` (threat model TM-D2). Unauthenticated requests get 401 with `WWW-Authenticate: Bearer realm="idavoll"` and no OAuth metadata, so clients do not start an OAuth flow Idavoll cannot complete. The endpoint accepts protocol revisions `2025-06-18`, `2025-11-25` and the current one.
2. **Later, as its own feature:** Idavoll becomes an OAuth 2.1 authorisation server for MCP: protected resource metadata (root and path-suffixed), authorisation server metadata, dynamic client registration, PKCE, refresh tokens with `offline_access`, user sign-in delegated to the existing OIDC login, and consent per client. It gets its own threat model section and security review before release.
3. Whether a deployment is reachable from Anthropic's cloud for Claude remote connectors is an operator decision, documented in the installation guide, never a default.

## Consequences

- The first MCP release works with Claude Code and Codex with per-person audit, and does not work with Claude Desktop or claude.ai remote connectors.
- No half-implemented OAuth surface is exposed.
- The OAuth authorisation server is tracked separately and can be prioritised by demand.
