# Roadmap

Work items live in beads (`bd ready`). This file only states phase intent. Update it when reality changes.

| Phase | Goal | Status |
|---|---|---|
| 0 Foundations | Charter review, scope, domain model, user journeys, threat model, architecture, ADRs, acceptance criteria, competitor/dependency assessment | done 2026-12-10. Open owner decisions stay tracked in beads |
| 1 First vertical slice | In order: 1 Accounts and teams, 2 Asset registry (form, snippet, external URL), 3 My Apps, 4 Sharing and marketplace, 5 MCP, 6 Artifact uploads, 7 Governance view and history. REST when a client needs it | in progress. All seven steps are built; open: verification with Cursor and Codex, risk-based confirmation for MCP edits |
| 2 Governance | Risk classification, deterministic policies, evaluations, evidence and findings, publication workflow, waivers, dashboard | not started |
| 3 Integrations | Backstage exporter, Git adapters, Ravner adapter (contracts verified 2026-12-12, see `architecture/ravner-integration-contracts.md`), reconciliation, security tool adapters | not started |
| 4 Operational enablement | Deployment adapters, production graduation, usage analytics, cost attribution, operational health, advanced discovery | not started |

Deployment orchestration is not an MVP prerequisite. Phase 1 order follows the adoption hypothesis (charter Amendment 1): the first goal is that one colleague pastes a script and another finds and uses it.
