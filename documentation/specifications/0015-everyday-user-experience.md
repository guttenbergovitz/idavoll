# Spec 0015: everyday user experience

- Status: approved (owner, 2026-12-12), not implemented
- Source: owner request 2026-12-12 to lower the cognitive and practical effort of the main journeys for non-technical employees; walkthrough of the web pages as a member on 0.13.3
- Bead: idavoll-c04
- Amends: ADR 0009 (typography, section 5)

## Who it is for

Two groups, decided by the owner:

1. **Office workers** who made a prompt, a Copilot or Gemini agent or a spreadsheet macro and have never used a terminal. They must be able to share and use things without a blocking question.
2. **Analysts** who write some scripts. They keep every field they have today, behind one extra click.

When the two conflict, the first group wins on what is visible and required. The second group keeps access to everything.

## Findings that this spec answers

Walkthrough on 2026-12-12, signed in as a member:

| Journey | Before | Main cost |
| --- | --- | --- |
| Find and use a colleague's asset | search, card, "How to use it" | low; prerequisites sit at the bottom of the sidebar |
| Register a script or prompt | one tile, then 9 fields at once | which fields matter is not visible |
| Register "Something else" | two tiles, then 12 fields | "What kind of thing is it?", "Where does it run?" and "Where does it live?" ask overlapping questions in the data model's terms |
| Share | a separate step on the asset page, in a sidebar shared with statistics and redaction | easy to miss, so assets stay private by accident |
| Owner's asset page | nine sidebar sections of equal weight | the irreversible redaction form is always open; its warning is the smallest text on the page |
| First visit after sign-in | the logo leads to a page written for decision-makers ("control plane", "Shadow IT", a stale "Phase 0" badge) | no obvious next step |
| Reading | uppercase tracked field labels, light grey text, warnings at 11 to 12 px | tiring, and weak for people with low vision |

Kept because they work: the "What is it?" tiles, "How to use it" at the top of the asset page, the simple Discover page, "Private until you share it".

## 1. Words

1. Navigation: **Find** (was Discover), **My things** (was My Apps), **Teams** (was My Team; the page is already titled Teams), How it works. The main button is **Share something** (was Register). Paths stay the same, so links keep working.
2. Registration form: the submit button is **Save**. Field labels:

   | Before | After |
   | --- | --- |
   | What is it for? | What does it do? |
   | Snippet / Prompt | The text or code / The prompt |
   | Where does it live? | Made with |
   | What area of work is it for? | Area |
   | Language | Colour it as |

3. Tile descriptions use plain words. File formats and protocols (`SKILL.md`, zip, MCP) move to the hint under the field that needs them.
4. Status labels carry a short explanation where they are shown, for example "Not reviewed: nobody has checked this yet" and "Private: only you can see it".
5. Documentation and UI copy never describe users as unskilled. Write for "people who do not work in IT".

## 2. Registering

1. The "What is it?" tiles stay as they are. For "Something else", "How do you want to add it?" stays visible.
2. Visible after the tiles, in this order: **Name**, **What does it do?**, the content field for the chosen tile (text, file or link), **Who can see it?**. Nothing else is visible by default.
3. **Who can see it?** offers one unticked checkbox per team the person belongs to ("Everyone in Finance"), with the line "Leave every team unticked to keep it to yourself". Nothing is ticked by default, so a new asset is private. Next to Save, a note says "Only you will see it." or "Your team will see it." (A disabled "Only me" checkbox was tried and read as unavailable.) Saving with teams registers and shares in one step, through the existing `register` and `share_with_teams` actions, so audit and policies are unchanged. A person in no team sees "Only me" and a line saying they can share once they join a team.
4. Everything else moves under a closed **More details (optional)** section: Made with, Area, tags, "How do people use it?", "What do they need first?", Colour it as, the optional link, and for "Something else" the kind of thing and where it runs. The section opens by itself when one of its fields has a validation error.
5. For "Something else" the kind of thing defaults to "Other", so it is no longer required before saving. "Where does it run?" keeps its current default for the chosen tile.
6. A script registered through "A script" already runs on "The user's own computer". The "Nowhere, it is reference material" seen in the walkthrough came from the development seed data, which is corrected.
7. The secret warning (spec 0009) and the platform warning (spec 0011) appear next to the Save button, where the person is looking, in the same way as today.
8. Editing (`/assets/:id/edit`) uses the same layout, with More details open from the start: every asset has a category and a platform, so the section always holds values the owner may want to change. The owner can close it.

## 3. Asset page

1. Main column order: title, owner and status labels, **You will need** (prerequisites, shown only when there are some), **How to use it**, then the content, download or link.
2. Owner's sidebar order: **Who can see it** (the current sharing control), details (Area, Made with, tags), activity counts ("Last 30 days"), revisions, then a closed **Something leaked?** section that holds the redaction form, its warning at body size, and the redaction history.
3. A visitor's sidebar: details only (activity counts stay owner-only, spec 0013). No empty sections.

## 4. First visit

1. After sign-in, and when a signed-in person opens `/`, Idavoll shows Find (`/discover`). The landing page stays for people who are not signed in. The logo links to Find for signed-in people.
2. Find shows a **Share something you made** button next to the title.
3. The landing page loses the "Early development · Phase 0" badge.

## 5. Typography (amends ADR 0009)

1. Form field labels are sentence case, normal weight, at least 14 px, `neutral-700` on light and `neutral-200` on dark.
2. Body text, hints and warnings are at least 14 px and no lighter than `neutral-600` on light (`neutral-300` on dark). Micro-text (`text-2xs`) is only for metadata such as dates and counts.
3. Uppercase tracked micro-labels remain for section headings and eyebrows, so the family resemblance with Ravner stays.
4. The change is made in the shared components (`CoreComponents`, `Layouts`) first. Governance pages change only through those components; their layout is not redesigned.

ADR 0009 gets an amendment note pointing here.

## 6. Out of scope

A step-by-step wizard, automatic detection of what was pasted or uploaded, "Request access" (bead idavoll-1bd), MCP changes, redesigning governance and token pages, translations.

## 7. Acceptance and tests

1. Registering a prompt needs only Name, What does it do? and the prompt; More details is closed; the result is private. LiveView test.
2. Registering with a team ticked creates the asset and its share in one save, with both recorded in the audit history. Context and LiveView tests.
3. A validation error inside More details opens it and shows the error. LiveView test.
4. "Something else" saves with kind "Other" when the kind is not chosen. Test.
5. The seeded sample script runs on the user's own computer. Seed test.
6. A signed-in person opening `/` or signing in lands on `/discover`; a signed-out person sees the landing page. Controller and LiveView tests.
7. The owner's asset page shows the redaction form only inside the closed "Something leaked?" section; visitors never see it. LiveView test.
8. Existing tests pass, updated where labels or element positions changed. Element ids stay stable where possible.
9. Screens checked by hand in light and dark mode at 1280 px and 390 px wide, with screenshots compared before and after.
