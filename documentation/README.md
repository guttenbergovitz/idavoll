# Documentation

Guides, by audience:

- `guides/user-guide.md`: registering, sharing, finding and using assets in the web interface.
- `guides/mcp.md`: connecting an AI assistant (tokens, OAuth), the full tool reference, limits and troubleshooting.
- `guides/administrator-guide.md`: roles, teams, platforms, categories, governance content access, redaction and audit.
- `operations/configuration.md`: every environment variable and fixed limit.
- `development.md`: set-up, quality gate, code layout, enforced rules, tests and releases.

Reference and background:

- `product/charter.md`: foundational mandate, with Amendment 1 on top.
- `product/charter-review.md`: decisions D1 to D11 and the first vertical slice.
- `product/alternatives-assessment.md`: alternatives judged against Idavoll's goals.
- `architecture/domain-model.md`: contexts, entities, invariants and operations for the first slice.
- `architecture/asset-access-and-contribution.md`: contribution methods, access methods and prerequisites (checked against the vendor documentation of fifteen platforms), storage and untrusted content.
- `architecture/threat-model.md`: threats, mitigations and security regression tests for the first slice.
- `architecture/ravner-integration-contracts.md`: what Ravner actually exposes (REST, MCP, webhooks, tokens) and the gaps against charter section 13. No adapter yet.
- `adr/`: architecture decision records. 0001 process, 0002 deployment and tenancy, 0003 authentication, 0004 clients and domain services, 0005 asset concepts and storage, 0006 Ash for governance domains, 0007 explicit source representation, 0008 MCP authentication, 0009 UI design system, 0010 governance content access, 0011 OAuth authorisation server, 0012 platform allow-list, 0013 MIT licence.
- `specifications/`: feature specs with acceptance criteria (0001 review fixes, 0002 My Apps, 0003 sharing and marketplace, 0004 MCP, 0005 to 0010 review fixes, governance view, redaction, OAuth, secret detection and uploads, 0011 platforms, skills and guided use, 0012 snippet highlighting, 0013 usage counters, 0014 categories and tags, 0015 everyday user experience).
- `security/`: security reviews and their findings, and deployment hardening.
- `operations/deployment.md`: container image and single-host deployment.
- `research/`: spikes and investigations with evidence (0001 MCP client compatibility).
- `roadmap.md`: phase intent. Tracked work lives in beads.
