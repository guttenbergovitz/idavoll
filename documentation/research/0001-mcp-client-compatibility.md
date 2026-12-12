# Research 0001: MCP client compatibility and authentication

- Date: 2026-12-10
- Bead: idavoll-2be.5 (spike), threat model TM-D6
- Question: how do real MCP clients authenticate to a remote Idavoll MCP endpoint, and is a personal access token (ADR 0003) enough?

## Method

1. Read primary documentation: the MCP authorization specification, Claude Code MCP documentation, Anthropic's help article on custom connectors.
2. Ran a throwaway Streamable HTTP MCP server (Python standard library, outside the repository, deleted afterwards) on `localhost`. It required `Authorization: Bearer <token>`, answered 401 with `WWW-Authenticate: Bearer resource_metadata="…"` otherwise, served stub OAuth metadata, rejected dynamic client registration, and logged every request.
3. Connected the clients installed on the owner's machine using temporary configuration, removed afterwards.

## Results

| Client | Version | Static bearer token | Behaviour without a token | Protocol version sent | Verified by |
| --- | --- | --- | --- | --- | --- |
| Claude Code | 2.1.15 | Works: `claude mcp add --transport http <name> <url> --header "Authorization: Bearer …"`, status "Connected", `initialize` and `tools/list` succeed | Follows the MCP authorization flow: reads `WWW-Authenticate`, fetches `/.well-known/oauth-protected-resource`, then `/.well-known/oauth-authorization-server`, then attempts dynamic client registration (`POST /register`) | `2025-11-25` | Test |
| Codex CLI | 0.175.0 | Configurable: `codex mcp add <name> --url <url> --bearer-token-env-var <VAR>`. A live session with the token was not exercised (needs a signed-in Codex session) | Detects OAuth when the server is added, fetches `/.well-known/oauth-protected-resource/mcp` (path-suffixed form of RFC 9728), then authorization server metadata, then attempts dynamic client registration | not observed | Test (configuration and OAuth probing only) |
| Cursor | app installed | Not verified. `cursor agent` refused to run until `cursor-agent update` is run, which would change installed software. Cursor's documentation URL redirected to an unrelated domain and was not followed | Not verified | not observed | Not verified |
| Claude Desktop and claude.ai (remote "custom connectors") | n/a | Possible only as a fixed credential that, on Team and Enterprise plans, every member uses: no per-person identity | Uses OAuth with the server. To stay signed in the authorisation server must issue refresh tokens; Claude requests `offline_access` when listed in `scopes_supported` | not observed | Documentation (Anthropic help article 11175166) |

Further facts from the sources:

- Claude remote connectors connect **from Anthropic's cloud**, for every Claude client including Claude Desktop. The MCP server must be reachable from the public internet on port 443, or allowlist Anthropic's IP ranges. A self-hosted Idavoll on a private network is not reachable this way.
- Local servers in `claude_desktop_config.json` use the local machine, so a local bridge could reach a private Idavoll. Not tested.
- The MCP authorization specification makes authorization optional. When implemented over HTTP, the server MUST publish OAuth 2.0 Protected Resource Metadata (RFC 9728) and point to it from `WWW-Authenticate`; clients and authorisation servers SHOULD support dynamic client registration (RFC 7591).
- The current MCP protocol revision is `2026-07-28` (stateless, `server/discover`). The tested Claude Code still negotiates `2025-11-25`, so the server must accept the handshake-based revisions.

## Conclusions

1. A personal access token sent as `Authorization: Bearer` is enough for developer CLIs (Claude Code confirmed, Codex configurable). This keeps per-person identity and audit, as ADR 0003 requires.
2. If the server advertises OAuth metadata it cannot honour, clients start an OAuth flow and fail with confusing errors (Codex printed a registration failure). Until Idavoll is an OAuth authorisation server it must not advertise one: answer 401 with `WWW-Authenticate: Bearer realm="idavoll"` and no `resource_metadata`. (Resolved: Idavoll became an OAuth authorisation server in ADR 0011 and now advertises `resource_metadata`.)
3. Per-person access from Claude Desktop and claude.ai needs Idavoll to act as an OAuth 2.1 authorisation server for MCP (PKCE, dynamic client registration, refresh tokens, protected resource metadata at both the root and the path-suffixed well-known URLs), with sign-in delegated to the existing OIDC login. It also needs the deployment to be reachable from Anthropic's cloud. This is a substantial security surface and a deployment decision, not a detail of the MCP feature.
4. Accept handshake-based protocol revisions (at least `2025-06-18` and `2025-11-25`) as well as the current revision.

## Follow-up against the real endpoint (2026-12-10, feature/mcp)

| Client | Result |
| --- | --- |
| Claude Code 2.1.15 | `claude mcp list` reports "Connected" with a personal access token. A model-driven session could not run because the local account had no credit. |
| Codex CLI 0.175.0 | Full run: the model called `search_assets` and `list_my_assets` through Idavoll and returned the right titles. Server passed in one invocation with `-c mcp_servers.idavoll.*`, nothing written to the user's configuration. |
| Cursor agent 2025.09.18 | Not working yet. `cursor-agent update` did not upgrade it. It sent requests without the configured `Authorization` header, received 401 and then probed for OAuth metadata anyway. Retest with a current Cursor (bead idavoll-2be.16). |

## Open points

- Verify Cursor once `cursor-agent` may be updated, or by configuring the Cursor app by hand.
- Exercise a Codex session with a bearer token.
- Check which protocol revisions `ash_ai` (latest 1.5.6; Ravner uses 1.0.3) supports, and whether it can return the 401 described above, before building the MCP feature.
