# ADR 0012: Platform as a first-class attribute with an administrator-managed allow-list

- Status: accepted (owner approved the design on 2026-12-11; implemented in 0.5.0, spec 0011)
- Date: 2026-12-11
- Spec: `documentation/specifications/0011-platforms-skills-and-guided-use.md`
- Amends: ADR 0005 (asset concepts), the `execution_environment` field stays but no longer carries the platform

## Context

Employees build things on many vendor platforms (Claude, ChatGPT, Gemini, Copilot, Bolt, Lovable and others). Most of those assets live on the vendor's side, so Idavoll can only point to them and explain how to get access. Administrators still need to know which platforms are in use and to express which ones the organisation accepts. The owner also wants non-technical people to register and use assets without learning product vocabulary.

## Decision

1. Every asset has a required reference to a `Platform`. Platforms are an Ash resource with a status (`allowed`, `tolerated`, `review`, `prohibited`) and an optional `block_registration` flag, changed only by governance administrators and audited.
2. A built-in list of known platforms is seeded and starts as `tolerated`; platforms added later, and `other`, start as `review`. Administrators can add their own.
3. A prohibited platform produces a warning with an explicit confirmation and a governance flag. Blocking is opt-in per platform. The flag is derived from the current status, not stored per asset.
4. Platform status is an advisory signal and the first input to a later risk classification. It does not replace policy evaluation.
5. Assets held by Idavoll and assets only referenced on a vendor platform share one model; the type and platform decide which fields and which "How to use it" template apply.

## Considered options

- **Free text platform on the asset:** no governance, no filtering, spelling drift. Rejected.
- **Fixed enum in code:** needs a release for every new platform and cannot hold an administrator decision. Rejected.
- **Always block prohibited platforms:** pushes people to register nowhere and hide assets, against the enablement-first stance (charter Amendment 1). Rejected as a default; kept as an option per platform.

## Consequences

- A data migration assigns existing assets to `other`.
- The governance index gains a platform filter and a flagged filter.
- The "How to use it" templates depend on vendor documentation and age. Each carries a `verified_on` date shown to the reader.
- Revisit when risk classification lands: platform status may become one input among several.
