# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html). Before 1.0.0, minor versions may contain breaking changes.

## [Unreleased]

## [0.14.2] - 2026-12-25

Visual parity with Ravner: the same design tokens, buttons and themes across Idavoll.

### Changed
- Fonts: DM Sans, DM Serif Text and DM Mono replace Lato. Titles use the serif, labels and eyebrows the mono face.
- Colours: warm palette with light, dark and royal themes, set in the header switch. Components use theme tokens instead of fixed grey utilities.
- Buttons, cards, lists and inputs use the Ravner `btn-line`, `card-line`, `list-line` and `input-line` classes.
- Footer: muted surface with a hairline border, in place of the dark band.
- Ravner component module (`IdavollWeb.DS`) is copied in for later use; no page uses every part of it yet.
- Decisions recorded in ADR 0009, amendments 2 and 3.

### Fixed
- Pages no longer request the removed Lato font, which logged a 404 on every page.

## [0.14.1] - 2026-12-25

Security patch: Elixir and OTP toolchain upgrade. No change to app behaviour.

### Security
- Elixir 1.19.3 → 1.20.5, Erlang/OTP 28.3.2 → 28.3.3. Fixes CVE-2026-49762 (unbounded integer parsing in `Version`, CPU and memory exhaustion), CVE-2026-75758 (uncontrolled recursion in `inspect`/`List.to_string`) and CVE-2026-97209 (insecure temp file in `mix deps.partition`). Pinned in `.tool-versions` and `Dockerfile`.

## [0.14.0] - 2026-12-12

Easier everyday use for people who do not work in IT (spec 0015).

### Changed
- Plain words: the header says Find, My things, Teams and Share something; forms ask "What does it do?", "Made with", "Area" and "Colour it as".
- Sharing something shows four fields: name, what it does, the content and "Who can see it?". You can share with your team in the same save. Everything else is under "More details (optional)", which opens by itself when one of its fields needs fixing. "Something else" no longer has to pick a kind; it is saved as Other.
- The edit form uses the same layout, with More details open.
- The asset page shows "You will need" before "How to use it". The owner's side column starts with "Who can see it", and removing a leaked secret sits behind "Something leaked?".
- Signing in, and the logo, take you to Find, which has a "Share something you made" button. The landing page is for people who are not signed in, and lost its stale "Phase 0" badge.
- Form labels, hints and warnings are larger and darker (ADR 0009, amendment 1).

### Fixed
- The sample script in the development seeds runs on the user's own computer, not "Nowhere".

## [0.13.3] - 2026-12-12

CI is green again.

### Fixed
- CI failed at compile since 0.13.0: a cached build from before the `boundary` compiler made it report false warnings about `Idavoll.Repo` and `IdavollWeb.Endpoint`. CI now compiles the project from scratch.

## [0.13.2] - 2026-12-12

Complete documentation by audience, and corrected "How it works" copy.

### Added
- Guides for each audience: a user guide, an MCP guide with the full tool reference, an administrator guide, a configuration reference for every environment variable, and a development guide. The README links to them by task.

### Fixed
- "How it works" no longer says that "Request access" notifies the owner. No notification exists yet; the page now tells people to ask the owner shown on the asset page.
- Stale statements in spec 0004, spec 0009, research 0001 and ADR 0012 now match the implementation.

## [0.13.1] - 2026-12-12

Documentation: verified Ravner contracts, provider access findings and an up-to-date project status.

### Changed
- Documentation: the Ravner integration contracts are verified and written down (`documentation/architecture/ravner-integration-contracts.md`), the access methods are checked against GitHub Copilot Spaces, Power Apps, Power Automate, Slack and Teams, and the README, roadmap and documentation index describe what is built today.

## [0.13.0] - 2026-12-12

Compile-time enforcement of the web and core layers.

### Added
- The build enforces the layering with the `boundary` compiler: web code that calls `Idavoll.Repo` directly, or core code that calls into `IdavollWeb`, fails `mix compile --warnings-as-errors`.

## [0.12.0] - 2026-12-12

Ending governance grants early, a log of content reads, and a paged governance overview.

### Added
- Governance administrators can end a content grant before it expires, their own or a colleague's. The access log shows when a grant was ended and by whom, and every time content was actually read under it (shown on the page or downloaded).
- The governance overview shows 50 assets a page.

## [0.11.0] - 2026-12-12

Container image and single-host deployment, a working HTTPS redirect for localhost, and patched dependencies.

### Added
- Container image and single-host deployment: a Phoenix release `Dockerfile` (Debian slim, non-root, `tini`, OCI labels), `compose.prod.yml` with PostgreSQL that runs migrations before each start, `.env.prod.example`, `task image` with an SPDX SBOM, and `documentation/operations/deployment.md`.
- Tests refuse a database that is not on this machine unless `ALLOW_REMOTE_TEST_DB=1`.

### Security
- `force_ssl` now really redirects requests for `localhost` and `127.0.0.1` to HTTPS. The 0.8.0 change removed the explicit exclusion, but Plug.SSL then applied its own default, which excludes those hosts.
- Updated `hpax` to 1.1.1 (EEF-CVE-2026-129527, EEF-CVE-2026-139970, EEF-CVE-2026-144493) and `decimal` to 3.2.1 (EEF-CVE-2026-137152).

## [0.10.1] - 2026-12-12

MIT licence.

### Changed
- Idavoll is now released under the MIT licence (`LICENSE`, ADR 0013). Until now the repository had no licence, which meant all rights reserved.

## [0.10.0] - 2026-12-12

Checked "How to use it" steps for nine vendors.

### Added
- "How to use it" has checked steps for links on ChatGPT, Gemini, Microsoft Copilot, Bolt, Lovable, Replit, Zapier, Make and n8n, and for n8n workflow files, each with the date and the vendor help page it was checked against. The ChatGPT steps warn that custom GPTs were retired on 11 December 2026 on most plans.

## [0.9.2] - 2026-12-12

Faster chunked reads of long text files.

### Changed
- Text files store their length and whether they contain control characters, so an assistant reading a long file in chunks no longer makes Idavoll count and scan the whole file for every chunk.

## [0.9.1] - 2026-12-12

Redaction hardening and a database cap on new files.

### Security
- Redaction records keep a keyed fingerprint of the secret instead of a plain SHA-256, so a guessed secret cannot be confirmed from the record. Redaction now also cleans the name, description, connector address, data statement and tags, refuses a change that would push a field or a revision past its limit, and the form says that backups and downloaded copies are not reached.
- The database refuses a new file over 5 MB, not only the application.

## [0.9.0] - 2026-12-12

Categories and tags for finding things.

### Added
- Categories and tags. Every asset has one category from a list governance administrators manage (Finance, HR and people, Sales and nine more; new ones at `/governance/categories`), and up to 10 free tags written by the owner. The forms suggest tags already in use. Discover filters by area of work and by tag, tags on cards and asset pages link to Discover, and the governance overview filters by category. MCP uses `category` and `tags` and `search_assets` filters by both. Existing assets are in "Other" (spec 0014).

## [0.8.0] - 2026-12-12

Client addresses behind a reverse proxy, and no OAuth rows in debug query logs.

### Added
- `TRUSTED_PROXIES` (addresses or CIDR ranges): behind a reverse proxy, rate limits now see each client's own address from `X-Forwarded-For`, read only from trusted proxies, instead of sharing the proxy's single limit.

### Security
- Debug query logs in development and tests no longer show rows from the OAuth tables (authorisation codes, clients, consents, refresh tokens).

## [0.7.1] - 2026-12-11

Shares are confirmed only for the content the owner saw.

### Fixed
- An assistant's request to share an asset records what the asset looked like. If the owner edits the asset before confirming, nothing is shared: the page explains why and offers only Decline, so the owner never confirms content they have not seen.
- An assistant reading an asset in parts is told that the asset changed, instead of "not found", when a new revision replaces the one it was reading.

## [0.7.0] - 2026-12-11

Usage counters and a contextual edit form.

### Added
- Usage counters: Idavoll counts views, opens, copies, downloads and reads by an assistant for each asset and day, without recording who. Owners see the last 30 days on the asset page, and Discover can order by "Most taken" and shows "N opens". Owners' own visits are not counted (spec 0013).

### Changed
- The edit form asks only what fits the type. Skills, prompts, scripts, hosted assistants and connectors no longer ask where they run, skills, prompts and scripts show a link only when they have one, prompts have no language, and the fields change as soon as the type is changed. Hidden fields keep their stored values.

## [0.6.0] - 2026-12-11

Snippets that look like code, skills and agents, guided registration, connectors and OpenID Connect hardening.

### Added
- Connectors and MCP servers carry a connector address, how people sign in (none, organisation account, token or other) and a plain statement of what data they can reach. All three are required for the type, are shown in a Connector panel on the asset page, and the "How to use it" steps follow the sign-in method. MCP uses `endpoint`, `auth` and `data_touched`, and `get_asset` returns `connector` (spec 0011, section 3).
- Guided registration: "What is it?" offers a skill, a prompt, an app or agent on another platform, a script, a connector or something else, and then asks only for the fields that matter. Asset pages show a "How to use it" panel with plain steps chosen by type, source and platform, with the date and source of the check where one exists (only Claude skills so far, other steps say they are general guidance). MCP `get_asset` returns the same as `how_to_use` (spec 0011, section 5).
- Skills and agents as asset types. A skill stored as a file must be a `.zip` with `SKILL.md` (front matter with name and description) at its root or in its only top folder. The archive is read in memory, never unpacked; entry count, size, compression ratio and unsafe paths are limited. Blank name and summary are filled from `SKILL.md`. The asset page shows name, description, file list and an escaped `SKILL.md` preview, `SKILL.md` and small text files go through the secret scan, and MCP `get_asset` returns the skill metadata while `get_asset_content` returns the `SKILL.md` text (spec 0011, section 4).
- Snippets show as code: dark block with language label, line numbers and syntax colours for Elixir, JavaScript and HTML. Owners pick a language (plain text, Elixir, JavaScript, HTML, JSON, Bash, Python, SQL, YAML, Markdown) when registering or editing; MCP uses `language` (spec 0012).

### Changed
- Upgrade notes: `OIDC_AUTO_PROVISION` now defaults to `false`, so set it (with `OIDC_ALLOWED_DOMAINS`) if new users should be created at their first sign-in. Everyone is signed out once because the session cookie is now encrypted. Run the migration with `OIDC_ISSUER` set, see `documentation/security/deployment-hardening.md`.
- The registration page first shows only the "What is it?" choices. The form appears once one is chosen.
- Links and connector addresses may no longer contain a user name or password.
- The owner's own notes on an asset page are titled "Notes from the owner", the platform field reads "Where does it live?", and the type `llm_artifact` is labelled "AI assistant on another platform".

### Fixed
- The line numbers of a snippet no longer count an extra line after a final line break, and the owner's notes on an asset page no longer start with a blank gap.

### Security
- OpenID Connect hardening from security review 0001 (F2, F3, F6, F11, F12, F13, F14). Sign-in answers 429 above 20 attempts a minute per address, and discovery and signing keys are cached. Automatic account creation is off by default, and production refuses to start with it on and no domain allowlist. Sessions end after 12 hours of non-use, and sign-in deletes expired sessions. Weak RSA keys are refused. The session cookie is encrypted. `force_ssl` no longer excludes `localhost`. Users store the identity provider with their subject.

## [0.5.0] - 2026-12-11

Platform allow-list and registration warnings.

### Added
- Platform allow-list: every asset belongs to a platform (seeded with Claude, ChatGPT, Gemini, Microsoft Copilot, Bolt, Lovable, Replit, Zapier, Make, n8n, Idavoll and Other). Governance admins set each platform to allowed, tolerated, under review or prohibited, optionally block registration, add custom platforms and retire unused ones (`/governance/platforms`). Prohibited platforms warn before saving, flag the asset in governance and can be filtered on `/governance`; MCP uses `platform` and `confirm_platform_risk` (spec 0011 step 1, ADR 0012).

## [0.4.0] - 2026-12-11

Governance, OAuth for assistants, secret protection and file uploads.

### Added
- Idempotent development seeds (`task db-seed`): an administrator, two members, two teams, sample assets and one MCP token printed once. Dev only.
- OAuth 2.1 sign-in for MCP clients (Claude Desktop, claude.ai, Claude Code, Codex): dynamic registration, consent per client, PKCE, short-lived access tokens and rotating refresh tokens, and a "Connected apps" list on the tokens page (spec 0008, ADR 0011). Production needs `OAUTH2_SIGNING_SECRET`.
- Governance admins get a metadata-only overview of all assets, asset history, and audited, 15-minute content access with a reason (spec 0006, ADR 0010).
- Owners, and governance admins holding an active content grant, can redact an accidentally stored secret everywhere in an asset, including revisions and history. Each redaction is recorded with counts only, never the secret (spec 0007).
- Saving text that looks like a credential (cloud keys, tokens, private keys, password assignments) now warns first: the web shows a warning with "Save anyway", and MCP clients are told to ask the user before retrying with `confirm_secret_risk`. The confirmation is recorded without the secret (spec 0009).
- Upload one file per revision (txt, md, csv, json, yaml, yml, html, js, py, sh, pdf, zip; 5 MB, 25 MB per asset) when registering or editing, with a file card, an escaped text preview, safe downloads, and the secret warning and redaction for text files. Governance admins with an active grant can download and preview the current file. MCP shows file metadata and reads text files (spec 0010).

### Changed
- MCP (breaking): the file name is now `file.user_content.name` instead of `file.name`, as it is untrusted text, and `get_asset_content` requires `revision` when `offset` is above 0, so a new upload cannot switch the text mid-read.
- Redaction may now lengthen a text file up to 16 MB (uploads stay at 5 MB), and redacts the file name too.
- README rewritten: what Idavoll is, why it exists, what works today and how to run it.
- Every signed-in screen now shares one page frame and width (title, lede, actions), with a clearer header: Register as a primary action, an active-page indicator and icon buttons for account, sign out and theme.
- Icons are Lucide throughout, replacing the Heroicons on the landing page.

### Fixed
- Governance pages now re-check the user on every event and message, so an administrator whose role is removed or whose account is disabled loses the index and any open content immediately (spec 0006).
- Icons were cropped instead of scaled at sizes other than 24px, which made the plus and other glyphs look uneven.

## [0.3.0] - 2026-12-10

AI assistants: use Idavoll from Claude Code, Codex and other MCP clients, with the owner confirming anything that changes who can see an asset.

### Added
- MCP endpoint (`/mcp`) for AI assistants: search, read, register and update assets (details and content together, all or nothing), and ask to share or retire them, with the same rules as the web. Verified with Claude Code and Codex (spec 0004, ADR 0008).
- Personal access tokens (`/tokens`, linked from your name in the header) with `read`, `write` and `manage` scopes, expiry and revocation. Only a hash is stored.
- Assistants ask before sharing or retiring: the request appears on the asset page and nothing changes until the owner confirms it. Requests expire after 24 hours (spec 0005).
- Exact snippet text for assistants (`get_asset_content`, in chunks with a SHA-256) and a Download button for each revision.

### Fixed
- Retired assets are readable only by their owner, also by direct link.

### Security
- MCP responses mark text written by people as data, bound its length and strip control and bidirectional characters.
- MCP requests are rate limited per token and per client address.

## [0.2.0] - 2026-12-10

First working slice: one employee registers and shares something, a colleague finds it and uses it.

### Added
- Sign-in with OpenID Connect: authorisation code flow with PKCE, ID token signature verified against the provider JWKS, issuer bound to the configuration, and the email claim trusted only when the provider vouches for it (`email_verified`, or `OIDC_TRUST_EMAIL`). A development-only local sign-in blocks a production boot when enabled.
- Users and browser sessions. Only token hashes are stored. Open pages are signed out within a minute when a session expires, and immediately on sign-out or when a user is disabled.
- Teams and memberships ("My Team", `/teams`): governance administrators create teams, maintainers manage their team.
- Asset registration (`/assets/new`): describe something, paste a snippet or link something hosted elsewhere. The source representation is explicit (ADR 0007), assets start private, snippets are stored as immutable revisions with a SHA-256 hash, and retried or parallel submissions never create duplicates.
- Asset page with escaped content, a copy button, the destination host next to external links, prerequisites and a "not reviewed" marker.
- My Apps (`/my-apps`): your own assets, editing, new content saved as the next revision, earlier revisions for the owner, and retiring without deleting (spec 0002).
- Sharing with your teams from the asset page, and making an asset private again (spec 0003).
- Discover (`/discover`): shared, non-retired assets you can see, with search and a kind filter.
- Hints about similar assets you can already see while typing a name.
- Append-only history for teams, memberships and assets, with actor, channel, request id and action details. The database rejects edits to history and revisions.
- Documentation: domain model, threat model, ADRs 0002 to 0007, specs 0001 to 0003 and security review 0001.

### Changed
- Ash 3.40.1, AshPostgres, AshPhoenix and AshPaperTrail for governance domains (ADR 0006), and Req as the HTTP client.
- Core components (flash, button, inputs, table, list, header) restyled with plain Tailwind in the hairline style.
- `dns_cluster` upgraded from 0.2.0 to 0.3.1.

### Removed
- daisyUI and its themes, and the unused generated theme toggle component.

### Fixed
- Missing icons on the How it works page and in error messages. A test now checks every `lucide-*` name.

### Security
- Strict Content-Security-Policy on all browser pages, without `unsafe-inline` or `unsafe-eval`.
- Return paths with control characters are rejected. OAuth values and secrets are filtered from logs, and provider error text is not logged verbatim.
- Known gaps before a production deployment: rate limiting, stricter OIDC defaults and binding identities to the issuer (bead idavoll-2be.14).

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

[Unreleased]: https://github.com/guttenbergovitz/idavoll/compare/v0.5.0...HEAD
[0.5.0]: https://github.com/guttenbergovitz/idavoll/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/guttenbergovitz/idavoll/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/guttenbergovitz/idavoll/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/guttenbergovitz/idavoll/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/guttenbergovitz/idavoll/releases/tag/v0.1.0
