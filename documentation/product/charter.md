# Idavoll: Foundational Product & Engineering Mandate

> Source of truth for product intent. Status: **accepted as the starting point, open to challenge** (see `../roadmap.md`, Phase 0). Deviations require an ADR.

## Amendment 1 (2026-12-10, owner direction)

The sections below are the original mandate. Where this amendment conflicts with them, the amendment wins. Items marked *Proposed* in other documents are not decisions.

**Positioning.** Idavoll is an enablement-first platform with progressive governance capabilities, not a governance platform that tolerates citizen developers. It combines an internal application marketplace, a software catalogue and a reusable artifact library.

**Primary hypothesis.** Employees will voluntarily register and share software and other digital assets because Idavoll gives them immediate value. Everything in the first release serves testing this hypothesis.

**Fundamental journey.** Register, share, discover, and actually access or use the asset. A catalogue entry alone is not enough. See `../architecture/asset-access-and-contribution.md`.

Changes to the original text:

- **Sec. 2 and 10, MCP.** MCP is one registration interface, not the defining abstraction of the product. Web, MCP and REST are equal clients of the same domain services.
- **Registration and contribution.** Support several methods: manual web registration, direct code and snippet submission, file and artifact upload, external URL registration, repository references and imports, MCP-assisted registration, REST API registration, external discovery integrations. Contributors need no Git repository, deployed application, AI assistant or engineering knowledge. The first MVP supports manual registration, direct snippet submission, external references and MCP registration. The rest are designed for, not built.
- **Independent concepts.** Asset type, registration method, source representation, storage mechanism and execution environment are separate domain concepts. Internally stored artifacts and externally referenced assets are both supported, with versioning, ownership, access control, search and sharing.
- **Execution and untrusted content.** No mandatory execution environment. Uploaded code and artifacts are untrusted content.
- **Independence.** Idavoll stays independent of Claude, Ravner, Git providers and runtime providers. No target organisation is assumed to use Backstage, and the Backstage export does not take priority over the citizen developer experience.
- **Request path and analytics.** Idavoll stays outside the request path of the software it catalogues. Optional usage analytics through external integrations are allowed.
- **Deferred.** Ownership expiration and attestation, advanced reconciliation, and sophisticated policy evaluation. The first release keeps ownership, visibility to governance administrators and an auditable history.
- **Deployment assumption (sec. 7).** Self-hosted, single organisation, on Phoenix, LiveView, PostgreSQL and Oban. No additional infrastructure without demonstrated necessity.
- **Sec. 17, Phase 1.** Replaced by the first vertical slice in `charter-review.md`, section 5.
- **Unvalidated assumptions, not blockers.** Organisation size, staffing, deadlines and expected asset counts.

## 1. Product identity

**Name:** Idavoll. **Tagline:** Create. Share. Govern. **Category:** Citizen Software Asset Management (CSAM).

**Mission:** Provide organisations with an open-source, self-hosted, vendor-neutral control plane for discovering, registering, sharing, governing and managing employee-developed software.

The fundamental problem is not software creation. It is the loss of organisational visibility, ownership, accountability, security and lifecycle control. Idavoll must make responsible software creation easier than Shadow IT.

## 2. Product principles

- Governance through enablement, not bureaucracy.
- MCP-first, but never MCP-dependent.
- API-first and integration-friendly.
- Self-hosted and vendor-neutral.
- Runtime-agnostic.
- Progressive governance proportional to risk.
- Explicit ownership and accountability.
- Evidence-driven decisions.
- Secure by default.
- Minimal friction for non-technical users.
- Open-source first.
- Operational simplicity.

The product must remain useful independently of any particular LLM provider, cloud provider, source control system or deployment platform.

## 3. Product boundaries

Idavoll **is**: a citizen software registry, internal application marketplace, software ownership registry, governance control plane, lifecycle management system, risk and compliance management system, integration and reconciliation platform.

Idavoll **is not**: an AI application generator, an IDE, a Git hosting platform, a CI/CD engine, a monitoring platform, a vulnerability scanner, a container orchestration platform, a replacement for Backstage, a replacement for Ravner.

Integrate with existing capabilities rather than reimplementing them.

## 4. Target users

- **Citizen developers:** employees creating applications, bots, scripts, agents and automations without necessarily having software engineering expertise.
- **Business users:** employees discovering and using internal software.
- **Business owners:** accountable for purpose, usage, data handling and continuity.
- **Governance teams:** security, compliance, SRE, IT and AI governance.
- **Platform engineers:** managed execution environments and production onboarding.

Each audience gets an appropriate interface without unnecessary technical complexity.

## 5. Supported asset types

Web applications, desktop applications, scripts, chatbots, AI agents, MCP servers, automations, integrations, scheduled jobs, data processing tools, LLM artifacts, internal APIs, browser extensions, and other extensible types.

An asset may exist without a repository, deployment or conventional source code. The domain model must not assume every asset is a web application.

## 6. Reference architecture

```mermaid
flowchart TD
    CD[Citizen Developers]
    BU[Business Users]
    GT[Governance Teams]
    AI[AI Coding Assistants]

    CD --> UI[Phoenix LiveView]
    BU --> UI
    GT --> UI
    AI --> MCP[MCP Server]

    UI --> CORE[Idavoll Domain Services]
    MCP --> CORE
    API[REST API] --> CORE

    CORE --> DB[(PostgreSQL)]
    CORE --> POLICY[Policy Engine]
    CORE --> JOBS[Oban]
    CORE --> AUDIT[Audit Trail]

    JOBS --> ADAPTERS[Integration Adapters]

    ADAPTERS --> GIT[Git Providers]
    ADAPTERS --> RUNTIME[Runtime Providers]
    ADAPTERS --> RAVNER[Ravner]
    ADAPTERS --> BS[Backstage]
    ADAPTERS --> SCAN[Security Tools]
    ADAPTERS --> IDP[Identity Providers]
```

## 7. Technology stack

Preferred: Elixir, Phoenix, Phoenix LiveView, Ecto, PostgreSQL, Oban, Phoenix PubSub, ExUnit, OpenTelemetry.

Architecture: modular monolith; explicit Phoenix contexts and domain boundaries; supervised integration processes where appropriate; durable asynchronous jobs; versioned external contracts; adapter-based integrations; server-rendered, accessible UI; OCI-compatible container distribution.

Avoid unnecessary microservices, Kubernetes dependencies, premature event sourcing and distributed infrastructure. Introduce dependencies only when justified by documented requirements.

## 8. Core domain model

Design and formally document:

| Entity | Responsibility |
|---|---|
| Organisation | Governance and ownership boundary |
| Identity | Authenticated human or service identity |
| Team | Organisational ownership and access |
| SoftwareAsset | Canonical registered software asset |
| AssetVersion | Identifiable revision or release |
| Ownership | Business and technical accountability |
| SourceReference | Repository, artifact or source location |
| Deployment | Observed or declared execution instance |
| Integration | External system dependency |
| DataClassification | Information sensitivity |
| RiskAssessment | Evaluated risk profile |
| Policy | Governance requirements |
| PolicyEvaluation | Policy execution result |
| Evidence | Verifiable supporting information |
| Finding | Detected issue or discrepancy |
| Waiver | Explicit, time-limited exception |
| AuditEvent | Historical record of significant actions |
| Publication | Controlled visibility and distribution |

Distinguish declared metadata, independently observed facts and inferred conclusions. Do not present LLM-generated assertions as verified evidence. Model organisation boundaries from the beginning, but defer complex multi-tenant SaaS infrastructure until justified.

## 9. Lifecycle and governance

Registration, publication, deployment and operational approval are separate operations. Model lifecycle, publication, governance and runtime status as distinct dimensions, not one oversized status enum.

```mermaid
stateDiagram-v2
    [*] --> Draft
    Draft --> Experimental: Register
    Experimental --> Community: Publish
    Community --> Managed: Production graduation
    Experimental --> Retired
    Community --> Retired
    Managed --> Retired
    Retired --> Archived
    Archived --> [*]
```

- **Experimental:** minimal registration requirements, explicit ownership, restricted usage and data access, no implied production approval.
- **Community:** internal discovery and sharing, risk classification, applicable security controls, declared integrations, publication policy evaluation.
- **Managed:** formal business and technical ownership, engineering standards, operational readiness, monitoring, incident and recovery procedures, production onboarding.

Governance must be progressive and risk-based. A private calculator and a bot processing customer information must not face identical controls.

## 10. MCP-first registration

Ideal interaction: "Register this application in Idavoll and make it available to my team." The agent prepares registration metadata, resolves existing assets and submits the proposed registration.

```mermaid
sequenceDiagram
    actor User
    participant Agent as AI Assistant
    participant MCP as Idavoll MCP
    participant Core as Domain Services
    participant DB as PostgreSQL

    User->>Agent: Register this application
    Agent->>MCP: search_assets
    MCP->>Core: Search existing assets
    Core-->>Agent: Matching assets
    Agent->>User: Present proposed registration
    User->>Agent: Confirm
    Agent->>MCP: register_asset
    MCP->>Core: Authenticate and validate
    Core->>DB: Persist asset and audit event
    Core-->>Agent: Asset ID and registry URL
    Agent-->>User: Registration confirmed
```

Initial MCP tools: `search_assets`, `register_asset`, `get_asset`, `update_asset`, `get_asset_status`, `submit_for_publication`, `get_policy_requirements`, `get_findings`, `request_graduation`, `retire_asset`.

Requirements: structured input/output contracts; authenticated identity propagation; server-side authorisation; idempotent registration; duplicate detection; auditability; explicit confirmation for consequential operations; no arbitrary command execution; no unrestricted deployment privileges.

MCP, REST and web are clients of the same domain services. Never assume an AI assistant can access or export the source code of every artifact. Metadata registration must work independently of source transfer.

## 11. Internal application marketplace

The primary UI is designed for employees, not software engineers. Core navigation: Discover, My Apps, Register, My Team, Notifications. Governance administration is permission-controlled and separate.

Asset cards expose: name and purpose, owner, business department, usage instructions, access requirements, lifecycle, last verified date, governance status, application link where applicable.

Support search, filtering, categorisation, duplicate discovery and controlled sharing. Registration and discovery must provide value before deployment integrations exist.

## 12. Governance engine

A versioned, deterministic policy evaluation mechanism.

Dimensions: data sensitivity, personal data, external API access, secret management, external LLM usage, network exposure, user population, business criticality, source code availability, dependency risk, ownership continuity, operational readiness.

Outcomes: Pass, Fail, Warning, Not applicable, Unknown, Evidence required. **Unknown must never silently become Pass.**

LLMs may assist classification and remediation suggestions, but authoritative decisions stay deterministic, inspectable and auditable. Do not build a general-purpose policy language before concrete requirements justify one.

## 13. Ravner integration

Idavoll manages declared assets, ownership, intent and governance. Ravner provides observed infrastructure state, discovery, security findings, reachability and operational evidence through available or future contracts.

```mermaid
flowchart LR
    I[Idavoll] -->|Declared Assets| R[Ravner]
    R -->|Observed Assets and Evidence| I

    I --> REC[Reconciliation]
    REC --> A[Unregistered Asset]
    REC --> B[Missing Deployment]
    REC --> C[Unmanaged Instance]
    REC --> D[Metadata Drift]
    REC --> E[Unverified Ownership]
```

Requirements: stable external asset identifiers, versioned contracts, idempotent event processing, explicit evidence provenance, retryable synchronisation, integration health reporting, **no shared database**. Ravner stays optional. Do not assume Ravner implements every capability; verify its actual contracts before writing the adapter.

## 14. Backstage integration

Export registered assets as Backstage-compatible catalog entities. Idavoll stays authoritative for lifecycle and governance metadata; Backstage receives a projection.

Support: catalog entity export, stable component identifiers, organisation and ownership mapping, lifecycle mapping, links to Idavoll, governance annotations, synchronisation and deletion semantics. Start with a simple, versioned export; add an Entity Provider when required. Backstage is never a mandatory runtime dependency.

## 15. Security architecture

Document a threat model before exposing registration, integration or publishing interfaces. Address: authentication and authorisation, organisation isolation, OIDC, RBAC, service identities, secret handling, SSRF, malicious artifact uploads, supply chain, prompt injection through asset metadata, confused deputy, MCP tool abuse, audit integrity, data retention, resource exhaustion, integration credential isolation.

Treat submitted source code, artifacts, URLs and external metadata as untrusted. Idavoll never executes arbitrary employee-provided code inside its control plane.

## 16. Observability and success metrics

Instrument from the beginning. Metrics: registered assets, assets with verified ownership, active vs abandoned, publication conversion rate, time to register, governance assessment coverage, unresolved high-risk findings, expired waivers, unregistered observed assets, reused applications, production graduation rate, integration sync failures.

Where the total software estate is unknown, report coverage limitations instead of inventing a compliance percentage. No vanity metrics (e.g. lines of AI-generated code).

## 17. Delivery roadmap

See `../roadmap.md`.

## 18. Engineering discipline

Spec-driven development; ADRs; explicit domain invariants; behaviour contracts for adapters; database constraints for critical invariants; automated migrations; unit and integration tests; property-based tests where meaningful; security regression tests; documented failure modes; reproducible builds; dependency and vulnerability scanning; SBOM; documented backup and restore; minimal operational footprint.

Do not confuse passing tests with functional correctness. No placeholder implementations presented as finished features. Every completed feature has inspectable acceptance criteria and supporting evidence.

## 19. Open-source strategy

The core stays independently deployable and useful without proprietary infrastructure. Provide: installation instructions, container distribution, configuration docs, integration development guide, contribution guidelines, security disclosure policy, example organisation and assets, public architecture docs, extensible adapter contracts.

Evaluate Apache-2.0, MPL-2.0 and AGPL-3.0 and record the recommendation in an ADR. **No irreversible licensing decision without project owner approval.** Decided 2026-12-12: MIT (ADR 0013). Never embed employer-specific credentials, business data, internal URLs or proprietary requirements.

## 20. Initial agent instructions

Act as a principal software engineer and critical product architect. Before implementing functionality:

1. Inspect the existing repository.
2. Identify conflicts with this mandate.
3. Analyse open-source alternatives, including Ménagerai, VibeStack and Backstage.
4. Separate confirmed facts from assumptions.
5. Produce a concise product specification.
6. Establish bounded contexts and domain invariants.
7. Document the threat model.
8. Propose foundational ADRs.
9. Define measurable MVP acceptance criteria.
10. Prepare an incremental implementation backlog.

Do not begin bulk implementation. Present architectural conflicts, unresolved decisions, critical risks and the smallest useful vertical slice for human review. Challenge this mandate wherever its assumptions are weak, its complexity is unjustified or existing solutions offer a better approach.

The objective is not to maximise the amount of software produced. The objective is to minimise the amount of uncontrolled software an organisation must live with.
