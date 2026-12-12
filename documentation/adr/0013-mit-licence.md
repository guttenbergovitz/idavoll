# ADR 0013: Idavoll is released under the MIT licence

- Status: accepted (project owner, 2026-12-12)
- Date: 2026-12-12
- Bead: idavoll-6ka
- Replaces: the interim "all rights reserved" note in `README.md`

## Context

The charter (section 19) asks for a licence recommendation between Apache-2.0, MPL-2.0 and AGPL-3.0, with no irreversible decision without the owner's approval. Until now the repository had no licence file, which means all rights reserved: nobody else may use, copy or change the code. Idavoll is meant to be self-hosted by organisations, and its sibling Ravner is in the same position.

Options considered:

- **MIT:** shortest and most permissive. Anyone may use the code, also in closed products, without sharing changes. No explicit patent grant.
- **Apache-2.0:** as permissive as MIT, with an explicit patent licence and a duty to mark changes.
- **MPL-2.0:** changes to Idavoll's own files stay open; it can be combined with closed code.
- **AGPL-3.0:** whoever runs a changed Idavoll as a network service must offer the changes to its users. Many organisations forbid AGPL software, which works against self-hosting inside them.

## Decision

The owner chose **MIT** for Idavoll and for Ravner, on 2026-12-12. Copyright holder: Krzysztof Krzyś. The licence text is in `LICENSE` at the root of each repository.

## Consequences

- Anyone may use, change and redistribute Idavoll, including inside closed products, as long as the copyright and licence notice stay with it. There is no duty to share changes and no explicit patent grant.
- The decision cannot be withdrawn for copies already distributed under MIT. A later change of licence only affects later versions.
- Contributions are accepted under the same licence (inbound equals outbound). A contributor licence agreement is not required now.
- Dependencies are permissive (mostly MIT and Apache-2.0), which is compatible with releasing the application under MIT. A dependency under a copyleft licence would need a new look before it is added.
