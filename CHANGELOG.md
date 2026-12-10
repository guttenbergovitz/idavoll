# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html). Before 1.0.0, minor versions may contain breaking changes.

## [Unreleased]

### Added
- My Apps (`/my-apps`): your own assets, newest first, with retired ones marked. Signing in now lands here.
- Sharing with teams from the asset page, and making an asset private again. History records which teams (spec 0003).
- Discover (`/discover`): shared, non-retired assets the user can see, with search, a kind filter and cards showing owner, date and how to use it.
- Editing assets: details and prerequisites, new pasted content saved as the next revision, earlier revisions viewable by the owner, and retiring without deleting (spec 0002).

### Fixed
- Registration takes an explicit source representation (ADR 0007). Pasted content is never silently dropped, which would have happened for registrations through MCP. The registration method is set by the server.
- Parallel registrations with the same idempotency key now return one asset instead of failing.
- Open pages are signed out within a minute when a session expires, and immediately on sign-out or when a user is disabled.

### Security
- OIDC: an email claim is trusted only when the provider vouches for it (`email_verified`, or `OIDC_TRUST_EMAIL` for providers that omit the claim). An unverified email can no longer provision an account, pass the domain allowlist or receive bootstrap administrator rights.
- OIDC: the discovery issuer must match the configuration, endpoints must use https, redirects are not followed, `nbf`, `iat` and `crit` are checked, and malformed provider keys fail closed.
- Return paths with control characters are rejected. OAuth values and secrets are filtered from logs, and provider error text is not logged verbatim.

### Added
- Sign-in with OpenID Connect (authorisation code flow with PKCE, ID token signature verified against the provider JWKS) and a development-only local sign-in that blocks a production boot when enabled.
- Users, browser sessions (token hashes only in the database) and governance administrators bootstrapped from configuration.
- Teams and memberships on Ash with policies: administrators create teams, maintainers manage their team. Every change is recorded with actor, channel and request id in append-only history.
- "My Team" page (`/teams`) and account controls in the header.
- Asset registration at `/assets/new`: describe something, paste a snippet or link something hosted elsewhere. Assets are private to their owner, snippets are stored as immutable revision 1 with a SHA-256 hash, and retries with the same form never create duplicates.
- Asset page with escaped content, a copy button, the destination host next to external links, prerequisites and a "not reviewed" marker.
- Hints about similar assets the user can already see while typing a name.

### Security
- Strict Content-Security-Policy on all browser pages, without `unsafe-inline` or `unsafe-eval`. The theme bootstrap script moved from an inline `<script>` to `assets/js/theme.js`.

### Added
- Domain model for the first vertical slice and ADRs 0002 to 0006 (deployment and tenancy, authentication, clients and domain services, asset concepts and storage, Ash for governance domains as in Ravner).
- Threat model for the first vertical slice with security regression tests.
- Design for audited governance access to private content and for redacting secrets from history.

### Changed
- `dns_cluster` upgraded from 0.2.0 to 0.3.1.
- Core components (flash, button, inputs, table, list, header) restyled with plain Tailwind in the hairline style.

### Removed
- daisyUI and its themes. The unused generated theme toggle component.

### Fixed
- Missing icons in error messages and on the How it works page, caused by Lucide names that do not exist. A test now checks every `lucide-*` name.

## [0.1.0] - 2026-12-10

### Added
- Repository scaffold: Phoenix 1.8 and LiveView skeleton, local PostgreSQL via Docker Compose (host port 5433), Taskfile, beads issue tracking and agent configuration for Claude, Codex, Cursor and Kiro.
- Quality gate `mix precommit`: compile with warnings as errors, format check, `credo --strict`, `sobelow`, tests and dialyzer. `task precommit` also runs `mix hex.audit`.
- GitHub Actions CI on git flow branches, and Dependabot for Mix and GitHub Actions.
- Public landing page (`/`) with project overview, name and audience sections, and detail dialogs for Create, Share and Govern.
- Public "How it works" page (`/how-it-works`) with interactive explanations of the problem, the user journey, contribution methods and asset access.
- Lucide line icons through a `lucide-*` Tailwind plugin, alongside Heroicons.
- Self-hosted Lato typography and light and dark themes matching Ravner.
- Phase 0 documentation: product charter with Amendment 1 (enablement-first), charter review with proposed decisions and the first vertical slice, alternatives assessment, asset contribution and access model, ADR 0001.

### Changed
- Tailwind pinned to 4.3.2, because the 4.3.0 binary is killed on macOS.

### Security
- Phoenix upgraded from 1.8.17 to 1.8.18 for EEF-CVE-2026-121807 (excessive memory use when decoding socket messages).

[Unreleased]: https://github.com/guttenbergovitz/idavoll/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/guttenbergovitz/idavoll/releases/tag/v0.1.0
