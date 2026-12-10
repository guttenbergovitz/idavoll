# Spec 0002: My Apps

- Status: planned
- Bead: idavoll-2be.3
- Slice step 3 (`../product/charter-review.md`, section 5)

The owner manages what they registered.

Acceptance criteria:

1. `/my-apps` lists the signed-in user's assets, newest first, including retired ones marked as retired. Nobody else's assets appear.
2. The owner edits title, summary, type, link, execution environment, usage notes and prerequisites through `update_details`. Each save writes one history row.
3. Changing snippet content through `replace_content` creates the next revision (2, 3, …) with its hash. Earlier revisions stay readable to the owner and cannot be changed.
4. The owner retires an asset. It disappears from discovery but stays in My Apps and its history. There is no hard delete.
5. A non-owner cannot update, replace content or retire through the facade or by forging LiveView events (security test S2).
6. The asset page shows the owner an edit link and a revision list.
