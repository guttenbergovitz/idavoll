# ADR 0004: Clients and domain services

- Status: accepted
- Date: 2026-12-10
- Decision owner: Krzysztof Krzyś (charter review D2, charter Amendment 1)

## Context

The charter calls the product MCP-first. Amendment 1 corrects this: MCP is one registration interface, not the defining abstraction. Several contribution methods must behave identically.

## Decision

1. Web (LiveView), MCP and the later REST API are thin clients of the same domain service functions. No client contains business rules, authorisation or audit logic.
2. The first slice ships the web interface and an MCP interface. REST is added when a concrete client needs it.
3. Every domain operation takes the acting scope (person and channel) as its first argument. The channel (`web`, `mcp`, `api`, `system`) is recorded on the audit event.
4. Registration accepts an optional client-supplied idempotency key, so retries from any client do not create duplicates.

## Consequences

- Behaviour can be tested once at the domain level, plus a thin contract test per client.
- MCP tool schemas and later REST payloads are derived from the same input contract and must be versioned when they change.
- MCP-specific concerns (confirmation for consequential operations, output bounding against prompt injection) live in the MCP adapter and are covered by the threat model.
