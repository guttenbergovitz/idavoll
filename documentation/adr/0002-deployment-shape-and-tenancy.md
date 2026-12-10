# ADR 0002: Deployment shape and tenancy

- Status: accepted
- Date: 2026-12-10
- Decision owner: Krzysztof Krzyś (charter review D7, charter Amendment 1)

## Context

Idavoll is self-hosted. The charter asks for organisation boundaries from the start but warns against multi-tenant SaaS infrastructure before it is justified. Amendment 1 fixes the deployment assumption: one organisation, Phoenix, LiveView, PostgreSQL and Oban, no extra infrastructure without demonstrated necessity.

## Decision

1. One deployment serves exactly one organisation. Tables do not carry an `organisation_id`. The organisation's display name comes from configuration.
2. Runtime footprint: one Elixir release plus PostgreSQL. Oban is added with the first durable background job, not before. No object store, cache, search engine or message broker until a measured need exists.
3. Idavoll is never in the request path of the software it catalogues. It does not proxy, authenticate or gate traffic to catalogued applications.

## Consequences

- Simpler schema, queries and tests. No cross-tenant leak class to defend.
- Moving to several organisations per deployment later needs a migration that adds and back-fills an organisation key. Accepted as a cost.
- An Idavoll outage never stops catalogued software from running.
- Usage data that would need the request path (real usage, not clicks inside Idavoll) can only come from optional external integrations.
