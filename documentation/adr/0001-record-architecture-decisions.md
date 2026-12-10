# ADR 0001: Record architecture decisions

- Status: accepted
- Date: 2026-12-10

## Context

The charter (`documentation/product/charter.md`) requires spec-driven development and ADRs, and warns against irreversible decisions (notably licensing) without owner approval.

## Decision

Each significant decision gets a numbered Markdown file in `documentation/adr/` with Status (proposed, accepted, superseded by NNNN), Context, Decision and Consequences. ADRs are immutable once accepted; changes are made by a superseding ADR.

## Consequences

Agents and humans can discover why the system is shaped as it is. Proposed ADRs for stack choices, licensing (Apache-2.0 vs MPL-2.0 vs AGPL-3.0, owner approval required), tenancy and the policy model are tracked as beads.
