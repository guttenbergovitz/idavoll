# ADR 0009: UI design system, Ravner's visual language with Idavoll's own components

- Status: accepted (owner, 2026-12-10)
- Date: 2026-12-10
- Bead: `idavoll-261`
- Evidence: Ravner ADR 0010 (`../ravner/documentation/architecture/adr/0010-atomic-design-system-synergy-and-live-component-showcase.md`)

## Context

Ravner has a mature design system (Synergy): hairline borders, a neutral grey scale, Lato, uppercase micro-labels, line icons, 100+ templates built on tokens and atomic components. Idavoll serves non-technical employees and is a separate application with its own release cycle. Its first screens were built one at a time and drifted: each page chose its own container width, icons were a mix of Heroicons and Lucide, and the Lucide plugin cropped icons that were not 24 px.

## Decision

1. **Same visual language as Ravner.** Idavoll keeps Lato, the `neutral-*` scale, hairline borders, uppercase tracked micro-labels, light headings and the dark theme. The two products must look like one family.
2. **Idavoll's own small component set.** Components live in `IdavollWeb.CoreComponents` and `IdavollWeb.Layouts`, written as needed. No shared package and no copy of Synergy's atoms, molecules and organisms. Revisit extraction only when a second Ravner-family application needs the same components.
3. **One page frame.** Every signed-in screen uses `<.page>`: a single `max-w-6xl` container, eyebrow, title, optional lede and actions. Only the body may be narrower (`width={:prose}` for forms). Full-bleed marketing bands (landing, how it works) keep their own sections but use the same container width.
4. **Lucide is the only icon set.** Use `<.icon name="lucide-…">`. No Heroicons, no inline SVG, no icon npm package. The plugin scales the mask to the element size, so any `size-*` class is safe.
5. **No showcase page yet.** Ravner's `/admin/design-system` pays off at scale. Add one when Idavoll has enough components that finding or auditing them by reading code becomes a cost.
6. **Tokens before arbitrary values.** Micro-typography uses theme tokens (`text-2xs`), never `text-[11px]`. Add a token when a new size is needed.

## Considered options

- **Adopt Synergy wholesale or extract a shared package now:** couples two release cycles, and Synergy's dense admin patterns suit inventory management more than a registration and discovery journey for non-technical people.
- **Own, different visual system:** costs design effort and breaks the family resemblance that the companion relationship depends on.

## Consequences

- New screens start from `<.page>` and existing components. Deviations from the frame need a reason in review.
- Tokens drift from Ravner unless someone checks. Track Ravner's `app.css` token changes when touching shared tokens.
- Components are cheap to change now and costly to standardise later, so keep them few and documented in code (`@doc`).

## Amendment 1 (2026-12-12): readable forms and body text

Spec 0015 (owner decision) changes point 1 for forms and body text, because most Idavoll users do not work in IT:

- Form field labels are sentence case, normal weight, at least 14 px, `neutral-700` (`neutral-200` dark).
- Body text, hints and warnings are at least 14 px and no lighter than `neutral-600` (`neutral-300` dark). `text-2xs` is for metadata such as dates and counts only.
- Uppercase tracked micro-labels stay for section headings and eyebrows, so Idavoll still looks like Ravner's family.

The shared components (`CoreComponents`, `Layouts` and the form components) carry the change, so governance pages pick it up without a redesign.

## Amendment 2 (2026-12-25): follow Ravner's current design system

Owner decision. Ravner moved to the Seder-based design system after this ADR was accepted: DM Sans (UI), DM Serif Text (H1 only), DM Mono, the warm Guttenbergovitz palette (`--bg`, `--surface`, `--text`, `--border`, `--accent-action`, and the status tokens), and the atom classes `.btn-line`, `.btn-line-filled`, `.card-line`, `.input-line`, `.tab-line`, `.eyebrow`. Points 1 and 2 change as follows:

1. **Same tokens as Ravner.** Idavoll's `assets/css/app.css` carries Ravner's font faces, `@theme` tokens, `:root` and `.dark` colour tokens and atom classes. Lato and the `neutral-*` grey scale are retired. Ravner's `app.css` is the reference; a token change there is copied here in the same change.
2. **Components stay Idavoll's own.** Idavoll does not copy `RavnerWeb.DS` or `Synergy`. `CoreComponents` and `Layouts` use the shared atom classes, so both products look and behave the same without a shared package.

3. **Three themes, as in Ravner:** light, dark and royal. Royal is a dark palette (`data-theme=royal`) that also gets the `dark:` variants. The header shows a royal (crown) button next to the existing sun and moon buttons, and it hides itself while royal is active. The theme is stored in `phx:theme`.

Points 4 to 6 and Amendment 1 still apply, with `neutral-*` read as the equivalent Ravner token (`--text`, `--muted`, `--border`).

## Amendment 3 (2026-12-25): copy Ravner's components for style parity

Owner decision: Ravner is the older sibling and the reference. Idavoll copies Ravner's functional components, markup, styles and solutions where they fit, to get style parity. This replaces point 2 of the decision and the "no copy of Synergy" rule of Amendment 2.

1. **Component module.** `IdavollWeb.DS` (`lib/idavoll_web/components/ds.ex`) is a copy of `RavnerWeb.DS` from Ravner `origin/main`, with the module renamed. The Ravner brand mark and wordmark are not copied; Idavoll keeps its own mark. Copies are one-off: when Ravner changes a shared component, the change is ported here in a separate commit, with a note of the Ravner commit it came from.
2. **Icons.** The copied components use Heroicons (`hero-*`), as Ravner does. Idavoll's vendored Heroicons plugin provides them. Amendment 1 of ADR 0009 (readable text sizes) still applies.
3. **Shared components first.** `IdavollWeb.CoreComponents` (button, input, page header, table) and the header navigation move to the Ravner patterns. Pages are migrated afterwards, one at a time, each checked in light, dark and royal.
4. **Not yet done.** The copied module is not used by any page yet. Component adoption and the header port are the next steps.
