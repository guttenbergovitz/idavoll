# Alternatives assessment

Date of research: 2026-12-10. GitHub figures (stars, last push, latest release) were read from the GitHub API on that date and will drift.

Scope: open-source and commercial alternatives to Idavoll, a self-hosted control plane to register, share and govern software built by non-professional employees with AI tools. Method: web search plus primary sources (repositories, GitHub API, official docs). Where a statement has no URL it is marked as an assumption.

## Summary

Menagerai is the only project found that targets a closely related problem (access control and visibility for vibe-coded internal apps, self-hosted, open source). It is early (created July 2026, 11 stars) and covers runtime access and usage, not ownership, lifecycle or risk-proportionate governance. Backstage is the mature catalogue but is built for engineering teams and repository-based registration. The remaining projects cover adjacent slices: MCP and skill registries, and a Microsoft kit that is no longer receiving feature work.

| Project | Type | Licence | Verdict | One-line reason |
| --- | --- | --- | --- | --- |
| Backstage | Open-source developer portal (CNCF incubating) | Apache-2.0 | Optional later export, borrow selectively | Entity model and entity-provider pattern are the de facto exchange format. Too heavy and developer-centred to be the citizen-developer front door. |
| Menagerai | Open-source access and catalogue layer for vibe-coded apps | LGPL-3.0 | Adjacent competitor, link rather than rebuild | Closest overlap. Complementary on runtime SSO and usage, thin on lifecycle and governance. |
| VibeStack | Not found as one product | Various | Ignore | Several unrelated projects share the name. None does registry or governance. |
| ToolHive Registry Server | Open-source MCP and skills registry | Apache-2.0 | Integrate or borrow | Governed catalogues, audit log and access control for MCP servers. Idavoll registers apps, not MCP servers. |
| Official MCP Registry | Community MCP server registry | MIT to Apache-2.0 transition | Borrow | Defines the registry API and metadata shape that MCP clients already speak. |
| Power Platform CoE Starter Kit | Microsoft governance templates for Power Platform | Not established (see entry) | Borrow ideas, otherwise ignore | Closest prior art for citizen-development governance. Archived and tied to Power Platform. |
| DronaHQ (commercial) | Commercial low-code platform with a vibe-coding governance offer | Proprietary (assumption) | Ignore as a product, read as market evidence | States the discover, classify, migrate model. Source is a vendor article. |

## Backstage

What it is: an open framework for building developer portals, hosted by the CNCF at incubation level. Source: https://github.com/backstage/backstage (README).

### Confirmed (with source URL)

- Licence: Apache-2.0. https://api.github.com/repos/backstage/backstage
- Activity: last push 2026-12-10, latest release v1.57.4 published 2026-11-27, about 35,000 stars, 737 open issues, not archived. https://api.github.com/repos/backstage/backstage and https://api.github.com/repos/backstage/backstage/releases/latest
- Entity model: YAML descriptors with `apiVersion`, `kind`, `metadata`, `spec`. Kinds include Component, Template, API, Group, User, Resource, System, Domain, Location. https://backstage.io/docs/features/software-catalog/descriptor-format
- Ownership: Component `spec.owner` is required and is one entity, commonly a team. The docs say it is for display and must not be used for runtime authorisation. Same page.
- Lifecycle: `spec.lifecycle` is required. Any value is accepted. The well-known values are `experimental`, `production` and `deprecated`. The docs tell organisations to define their own taxonomy. Same page.
- Descriptor files are normally named `catalog-info.yaml` and are ingested from locations (repositories). Same page.
- Extension points: entity providers (sync from a remote system, on a schedule or by webhook), custom processors (enrich or validate during ingestion) and incremental entity providers (paginated large sources). https://backstage.io/docs/features/software-catalog/external-integrations
- An MCP plugin exists that exposes Backstage actions as MCP tools to AI clients. https://github.com/backstage/backstage/blob/master/plugins/mcp-actions-backend/README.md
- Backstage's own catalogue status field is used for ingestion errors and warnings, not for governance states. Descriptor-format page above.

### Unverified / assumption

- Backstage has no built-in risk tiering, approval workflow or governance policy engine. I did not find one in the catalogue docs above. Scorecards and policy would come from plugins or commercial layers, which I did not assess.
- Registration is oriented to people who can commit a YAML file to a repository. This is inferred from the descriptor and location model. I found no Backstage documentation aimed at non-engineers.
- Running Backstage needs a TypeScript/Node team to build and maintain a portal. Inferred from the "framework for building" description, not measured.
- Backstage lifecycle values (`experimental`, `production`, `deprecated`) differ from Idavoll's (experimental, community, managed). A mapping is needed, not a rename.

### Overlap and gaps

| Idavoll capability | Backstage |
| --- | --- |
| Registry of software with owner and lifecycle | Yes (Component) |
| Internal marketplace for non-engineers | No evidence found |
| Risk-proportionate governance | Not in core (assumption) |
| Audit trail of governance decisions | Not found in catalogue docs (assumption) |
| MCP-first registration | Partial: MCP actions plugin exists, no registration flow found |

### Recommendation

Optional later integration on the export side: emit `catalog-info.yaml` or serve an entity provider endpoint for organisations that run Backstage. Idavoll does not assume Backstage is present and does not prioritise this over the citizen developer experience. Do not depend on Backstage as a runtime component.

## Ménagerai (Menagerai)

The product exists. The brand is "Ménagerai"; the repository, organisation and licence text use "Menagerai". The site is menager.ai.

### Confirmed (with source URL)

- What it is: a self-hosted control plane for vibe-coded internal apps with SSO through an OIDC provider, per-app RBAC, an app catalogue, audit logs and usage analytics. https://github.com/menagerai/menagerai and https://www.menager.ai/
- Licence: LGPL-3.0. https://api.github.com/repos/menagerai/menagerai
- Maintenance: repository created 2026-07-08, last push 2026-12-09, 11 stars, 2 forks, 4 open issues, not archived. https://api.github.com/repos/menagerai/menagerai
- Stack: TypeScript, Node.js 22 or newer, bundled SQLite with MongoDB as an alternative. Docker Compose quickstart. https://github.com/menagerai/menagerai
- Mechanism: a ForwardAuth gateway (Traefik today) authenticates and authorises each request to a protected app and injects identity headers. Authorisation is default-deny: status, user-deny, user-allow, role-allow. Same README.
- Identity: bring-your-own OIDC provider. Logto is the only one documented as supported. Same README.
- Agent surface: every admin action is a JSON API under `/api/admin` with personal API keys, OpenAPI 3.1 and a skills package for agents. Same README.
- Usage analytics: per-app and per-user activity, with an optional LiteLLM overlay of spend and tokens. Same README.
- Explicit non-goals: not an identity provider, not multi-tenant, not a PaaS, not an application security scanner. Same README.
- Latest GitHub release: not checked. The API call for releases was not made for this repository.

### Unverified / assumption

- Whether Menagerai models ownership, lifecycle stages or risk tiers. The README and site mention none. Absence in the README is not proof of absence in the code.
- Production adoption. 11 stars and a four-month history suggest little, but I did not look for users.
- Whether the maintainers plan MCP-based registration. Nothing found.
- How the LGPL-3.0 licence would constrain a bidirectional integration. Linking is allowed per the README statement; legal review is not done.

### Overlap and gaps

| Area | Menagerai | Idavoll |
| --- | --- | --- |
| Catalogue of internal apps | Yes | Yes |
| Runtime SSO and access enforcement | Yes (gateway) | No (out of scope) |
| Usage analytics | Yes | Not planned (Ravner for observed infrastructure) |
| Ownership and lifecycle | Not documented | Core |
| Risk-proportionate governance | Not documented | Core |
| Audit | Access and admin audit log | Governance audit trail |
| Agent-driven management | Admin API plus skill | MCP-first registration |

### Recommendation

Treat as the nearest competitor and a possible complement. Idavoll decides what an app is and what governance it needs. Menagerai could enforce who may open it. Consider a documented link field and a read-only sync rather than building a gateway. Track it for scope drift into lifecycle and governance.

## VibeStack

I could not find a single product called VibeStack that registers or governs citizen-built software. The name is shared by several unrelated projects.

### Searches tried

- "VibeStack vibe coded apps governance platform"
- "VibeStack internal app catalog governance AI-built apps enterprise registry"
- GitHub API lookups for the repositories listed below.

### Confirmed (with source URL)

| Project | What the source says | Licence | Last push / release |
| --- | --- | --- | --- |
| SlopDotCash/vibestack | A way to build an app with a coding agent where behaviour is written as rules, a formal model and code, checked by `pnpm check`. https://github.com/SlopDotCash/vibestack | MIT | push 2026-12-09, v0.4.2 2026-12-08 (https://api.github.com/repos/SlopDotCash/vibestack) |
| timurgaleev/vibestack | Sixty commands for AI coding assistants covering Claude Code, Cursor, Kiro and Codex CLI. https://github.com/timurgaleev/vibestack | MIT | push 2026-12-08, v1.63.0 2026-12-08 (https://api.github.com/repos/timurgaleev/vibestack) |
| princepal9120/vibestack | Community hub for AI coding tools and resources. https://github.com/princepal9120/vibestack | Not checked | Not checked |
| jeratomise/vibestack | Tracker of under-discovered GitHub tools for AI-assisted builders. https://github.com/jeratomise/vibestack | Not checked | Not checked |

The following appeared in search results and I read only the snippet: a Google Play "VibeStack: AI App Builder" (https://play.google.com/store/apps/details?id=com.vibecmd.vibestack), a design-system SaaS listing (https://www.sideprojectors.com/project/91282/vibestack-design-systems-for-ai-coders) and a tool discovery site (https://github.com/vibestack-io/).

### Unverified / assumption

- The requester may mean another product, or may have confused it with Menagerai, whose site and README discuss the same problem. This is a guess.
- None of the above is a registry or governance tool. Based on descriptions only, not on code review.

### Recommendation

Ignore. Ask the requester for a URL if a specific VibeStack was intended.

## ToolHive Registry Server (Stacklok)

### Confirmed (with source URL)

- What it is: a server that aggregates MCP servers, skills and plugins from Git repositories, Kubernetes clusters, upstream registries and internal APIs into named catalogues. Each catalogue has its own access control and audit trail. https://github.com/stacklok/toolhive-registry-server
- It implements the official MCP Registry API, uses PostgreSQL, OAuth 2.0/OIDC and role-based administration, and writes a SIEM-oriented audit log. Same README.
- Licence: Apache-2.0. https://api.github.com/repos/stacklok/toolhive-registry-server
- Maintenance: created 2025-10-10, last push 2026-12-08, v1.5.4 released 2026-11-16, 31 stars. Same API URL and https://api.github.com/repos/stacklok/toolhive-registry-server/releases/latest
- Written in Go (README requires Go 1.26 or later).

### Unverified / assumption

- Whether it can hold entries that are applications rather than MCP servers or skills. The README lists MCP servers, skills and plugins only.
- Fit as a dependency. Idavoll is Elixir, so integration would be over HTTP, not as a library.

### Overlap and gaps

Overlap: catalogue with per-catalogue visibility and an audit log. Gap relative to Idavoll: no concept of owner, lifecycle stage or risk tier is documented, and the audience is platform teams rather than citizen developers.

### Recommendation

Borrow: per-registry visibility by claim, source precedence and the audit field set. Integrate later if Idavoll needs to list MCP servers that citizen-built apps depend on.

## Official MCP Registry

### Confirmed (with source URL)

- What it is: a community-driven registry service that gives MCP clients a list of MCP servers. https://github.com/modelcontextprotocol/registry
- Status: API freeze at v0.1 announced 2025-10-24 while v1 is shaped. Same README.
- Licence: the project is moving from MIT to Apache-2.0. New contributions are Apache-2.0. Older contributions without consent stay MIT. The GitHub API reports no single licence. https://github.com/modelcontextprotocol/registry/blob/main/LICENSE
- Maintenance: last push 2026-12-09, v1.8.23 released 2026-12-06, about 7,550 stars. https://api.github.com/repos/modelcontextprotocol/registry

### Unverified / assumption

- Whether the registry metadata (`server.json`) suits internal apps that are not MCP servers. I did not read the schema.
- Whether the v0.1 freeze still holds after v1.8.x releases. The README text I read is dated 2025.

### Recommendation

Borrow the metadata conventions and the public-registry versus private-subregistry split when Idavoll exposes its own MCP surface. No integration needed.

## Microsoft Power Platform CoE Starter Kit

### Confirmed (with source URL)

- What it is: templates (Power Apps, Power BI reports, patterns) to help organisations adopt and govern Power Platform. https://github.com/microsoft/coe-starter-kit
- Status: the README says the capabilities are moving into the Power Platform admin centre (Inventory, Usage, Monitor, Actions) and that the kit is no longer receiving feature investment or updates. The repository is archived. https://github.com/microsoft/coe-starter-kit and https://api.github.com/repos/microsoft/coe-starter-kit
- Last push 2026-05-15, latest release CoEStarterKit-February2026 (2026-02-10), about 948 stars. https://api.github.com/repos/microsoft/coe-starter-kit
- Scope: Power Apps and Power Automate. Same README.

### Unverified / assumption

- Licence. The GitHub API returned no recognised licence (NOASSERTION) and the `LICENSE` file at the root of `main` was not retrievable in my check. Treat it as not established.
- Detailed governance flows (app audit, approval, compliance requests) are described from general knowledge of the kit, not from sources read in this research.

### Recommendation

Borrow ideas only: inventory, owner attestation, periodic review of apps. The platform is closed, tied to Power Platform and no longer evolving. Microsoft's admin centre is the live product for Power Platform estates and out of Idavoll's scope.

## DronaHQ (commercial)

### Confirmed (with source URL)

- A vendor article describes vibe-coding governance as three steps: discover shadow AI apps, classify them by risk, and migrate important ones onto a governed runtime. It cites a May 2026 RedAccess finding of about 380,000 publicly accessible assets built on vibe-coding and deployment platforms. https://www.dronahq.com/securely-govern-shadow-ai-apps/ (read in truncated form)

### Unverified / assumption

- Product features, pricing, licence and self-hosting options. I did not read the product pages. Assumed proprietary SaaS.
- The statistics are vendor-reported through a third-party citation and were not checked against the original.

### Recommendation

Ignore as a product. Useful as evidence that "discover, classify by risk, migrate" is how vendors frame the problem.

## Not assessed

Port, OpsLevel, Cortex and Roadie (commercial developer portals) were named in the brief and not researched, to keep the scope to registry and governance of citizen-built software. Kratix and Skilly (https://github.com/scalefocus/skilly, an Apache-2.0 registry for agent skills, v3.0.5 on 2026-12-03 per the GitHub API) appeared in results or the brief and were not assessed beyond that.

## Fit against Idavoll's goals

Status: **Proposed**, revised after Amendment 1 of the charter (enablement-first). The sections above record what other tools do. This section starts from what Idavoll must achieve and uses the tools only as evidence. Nothing here is a plan to copy a tool.

### Goals used as criteria

| ID | Goal | Source |
| --- | --- | --- |
| E1 | Voluntary adoption: a contributor with no repository, deployment, AI assistant or engineering skill can register something useful in minutes | Amendment 1 |
| E2 | Sharing and discovery: colleagues find an asset and can actually access and use it | Amendment 1 |
| E3 | Owners see that their work is used and reused | Amendment 1 |
| G1 | Governance administrators can see every asset, and the history of changes is auditable. Anything beyond that is progressive and deferred | Amendment 1, charter sec. 9 |
| O1 | Self-hosted single organisation on Phoenix, LiveView, PostgreSQL and Oban. No extra infrastructure without demonstrated necessity | Amendment 1 |
| O2 | Useful with no integration configured. Independent of Claude, Ravner, Git providers and runtime providers | Amendment 1 |
| O3 | Idavoll stays out of the request path of the software it catalogues | Amendment 1 |
| O4 | Integrate with existing tools instead of reimplementing them, when integration is justified | charter sec. 3 |
| B1 | Open source, vendor-neutral. Licence remains an owner decision (bead idavoll-6ka) | charter sec. 19 |

Organisation size, staffing, deadlines and asset counts are unvalidated assumptions and not blockers.

### What the evidence says

| Goal | Evidence from the tools reviewed | Consequence for Idavoll |
| --- | --- | --- |
| E1 low-friction contribution | Backstage registration is a YAML descriptor in a repository (inferred from its docs). Menagerai registers apps in an admin UI or API for IT. The MCP Registry and ToolHive describe MCP servers. None offers snippet paste, file contribution or "link an external app" for a non-engineer. | Contribution must work with a web form, a pasted snippet or a URL. This is Idavoll's own requirement. See `../architecture/asset-access-and-contribution.md`. |
| E2 access and use | Provider platforms gate access by licence, identity and group: Copilot Studio requires a per-user licence, Claude Projects share to an organisation, invited users or groups, and OpenAI is retiring Custom GPTs. | Model access methods and prerequisites as data. Do not model provider features as asset types. A link alone is not value. |
| G1 visibility and audit | Menagerai has an audit log and a catalogue but no owner, lifecycle or risk fields in its data model (design doc, 2026-12-10). Backstage requires owner and lifecycle but accepts any lifecycle string. | Ownership, an admin view and an audit trail are in the first slice. Lifecycle and risk tiers start simple and stay open. |
| O1 footprint | Menagerai needs Node.js, MongoDB, an OIDC provider and a gateway. Backstage is a Node application each adopter builds and hosts. | Phoenix, LiveView, PostgreSQL and Oban only. |
| O3 request path | Menagerai's value comes from a ForwardAuth gateway in front of every protected app. | Idavoll does not proxy or authenticate access to catalogued apps. Usage analytics, if wanted, arrive through external integrations. |
| O4 integration | Backstage is a common catalogue in engineering organisations. Not every organisation runs it, and the target organisation is not assumed to. | A Backstage export is a possible later integration. It does not take priority over the citizen developer experience. |
| B1 licence | Backstage and ToolHive are Apache-2.0, Menagerai is LGPL-3.0, the CoE Starter Kit has no stated licence. | Do not copy text or schemas from the CoE kit while its licence is unknown. |

### Build, defer or leave out

| Capability | Decision | Goal |
| --- | --- | --- |
| Registration through web form, snippet, external URL and MCP | Build in the first slice | E1 |
| Sharing with a team, My Apps, marketplace discovery | Build in the first slice | E2 |
| Documented access methods and prerequisites on each asset | Build in the first slice | E2 |
| Authenticated owner, admin view of all assets, audit history | Build in the first slice | G1 |
| First-party view and open events | Candidate for the first slice, scope to be agreed | E3 |
| File upload, repository import, REST for third parties, discovery integrations | Design for, build later | E1 |
| Duplicate and reuse discovery | Simple search first. Smarter duplicate detection later | E2, E3 |
| Optional usage analytics through external integrations | Allowed, later | E3, O3 |
| Backstage export | Optional later integration | O4 |
| Ravner adapter and reconciliation | Later, optional | O2, O4 |
| Ownership expiration, advanced reconciliation, sophisticated policy evaluation | Deferred | G1 |
| Gateway, SSO enforcement, per-app RBAC at runtime | Leave out | O3, O4 |
| Deployment, scanning, monitoring | Leave out. Consume evidence from other tools if ever needed | O4 |

### Do not copy

- Menagerai's gateway-centred architecture. It puts the product in the request path.
- Backstage's rule that registration means committing a descriptor to a repository.
- Backstage's free-text lifecycle as our model, and its entity model as our internal model.
- The CoE Starter Kit's data model, because its licence is unspecified and it is tied to Power Platform.
- The MCP Registry's `server.json` as the model for employee assets. It describes MCP servers.

### Where this analysis could be wrong

- Menagerai is young and moving (last push 2026-12-09). If it adds owners, sharing workflows and a contribution path for non-engineers, it overlaps with the first slice. Tripwire: re-read its data model before the first public release.
- The central bet, that people share voluntarily when it is easy and the result is usable, is untested. The first slice exists to test it. Measure time to register, shares, opens and reuse.
- Vendors can fold citizen-software features into their suites, as Microsoft's CoE kit README says is happening. Our remaining edge would be neutrality, self-hosting and low-friction contribution.
- If an access method needs a platform account, many shared assets will not be usable by many viewers. Prerequisites on the card reduce disappointment but cannot remove it.

## Implications for Idavoll (Proposed)

- The product is judged by whether a colleague can find an asset and use it. Governance capability grows behind that.
- Proposed ADR: Idavoll is never in the request path of governed software.
- Proposed ADR: the internal model is independent of Backstage and of any provider. Exports are documented projections.
- Do not build a gateway. Offer links and, later, optional analytics ingestion.
- Keep registration payloads simple, versioned and equal across web, MCP and REST. MCP is one client.
- Compare with the MCP Registry schema only when modelling MCP-server assets.

## Verification log

Checked directly by the maintainer session on 2026-12-10: Menagerai licence (LGPL-3.0), creation date, stars and last push; CoE Starter Kit `archived: true`, licence reported as NOASSERTION, last push 2026-05-15; Backstage latest release v1.57.4; ToolHive Registry Server Apache-2.0, v1.5.4; MCP Registry v1.8.23 with licence reported as NOASSERTION (mixed or in transition). All other claims rely on the cited sources and were not re-read.

## Open questions

- Which "VibeStack" did the requester mean? A URL would settle it.
- Resolved 2026-12-10: Menagerai's data model has no owner, lifecycle or risk fields. An app has `key`, `name`, `url`, `repo_url`, `auth_mode`, `status` (active, disabled or planned) and `description`. Source: https://raw.githubusercontent.com/menagerai/menagerai/main/design/rbac-and-data-model.md. Still open: whether newer commits add them.
- Is Menagerai's LGPL-3.0 licence compatible with the integration style Idavoll wants?
- What is the CoE Starter Kit licence? Resolve before borrowing any wording or data model.
- Should Idavoll register MCP servers and agent skills as first-class assets, or only apps that use them?
- How do Port, OpsLevel, Cortex and Roadie handle non-engineer owners? Not researched.
- Does the MCP Registry `server.json` schema fit internal apps? Not read.
