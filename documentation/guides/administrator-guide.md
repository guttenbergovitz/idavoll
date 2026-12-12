# Administrator guide

This guide is for governance administrators and the people who run an Idavoll instance day to day. It describes what the product does today. Installing and upgrading is covered in [`documentation/operations/deployment.md`](../operations/deployment.md).

## Roles

| Role | What it can do |
| --- | --- |
| Member | Register, share and find assets. Owns the assets they register. Can belong to teams. |
| Governance administrator | Everything a member can do, plus the pages under Governance, creating teams, and managing the members of every team. |

Inside a team, a person is either a **member** or a **maintainer**. Maintainers manage the membership of their own team. This is separate from the governance administrator role.

An account has a status of `active` or `disabled`. A disabled account cannot sign in, and its sessions end.

### How someone becomes a governance administrator

Set `IDAVOLL_BOOTSTRAP_ADMINS` to a comma-separated list of email addresses (see `.env.prod.example`). Idavoll reads it when it starts, trims and lower-cases each address, and gives the `governance_admin` role to a person **when their account is first created**. For example:

```sh
IDAVOLL_BOOTSTRAP_ADMINS=it-governance@example.com,security@example.com
```

Things to know:

- The variable only affects accounts created after it is set. Adding an address for someone who already has an account does nothing.
- The address must be vouched for by your identity provider (`email_verified`, or `OIDC_TRUST_EMAIL=true`). An unverified email never receives the role.
- Idavoll creates accounts only when `OIDC_AUTO_PROVISION=true`. In production that setting also needs `OIDC_ALLOWED_DOMAINS`, or the application refuses to start.
- In development, `admin@idavoll.local` is the bootstrap administrator and the dev sign-in form creates it.
- There is no screen or command to promote, demote or disable an account. The role and status are the `role` and `status` columns of the `users` table. Governance pages re-read the user on every event, so a demoted or disabled administrator loses access on the next action or page message (spec 0006, section 1).

Non-administrators who open a governance address are sent to the home page with "That page does not exist."

## Teams and memberships (`/teams`)

The page is called "Teams" in the navigation and "Teams and their members" on the page. Every signed-in person can read all teams and their members.

| Action | Who can do it |
| --- | --- |
| Create a team ("New team", "Create team") | Governance administrators only |
| Add a member by email, as Member or Maintainer ("Add member") | Governance administrators, and maintainers of that team |
| Remove a member (the remove icon) | Governance administrators, and maintainers of that team |

Details:

- A person can be added only after they have signed in once. Otherwise the page says "Nobody with that email has signed in yet."
- Team names must be unique. The slug is made from the name.
- The page has no control for renaming a team, deleting a team, or changing a member's role. To change a role, remove the person and add them again.
- Membership decides who sees shared assets, so treat changes as access changes. They are recorded in the audit history.

## Platforms (`/governance/platforms`)

Every asset belongs to a platform: where it is built or runs. Reach the page from the "Platforms" link on `/governance`. Background: [ADR 0012](../adr/0012-platform-allow-list.md) and [spec 0011](../specifications/0011-platforms-skills-and-guided-use.md).

Idavoll starts with Claude, ChatGPT, Gemini, Microsoft Copilot, Bolt, Lovable, Replit, Zapier, Make, n8n, Idavoll and Other. The built-in ones start as Tolerated. Other, and any platform you add, start as Under review.

| Status label | Effect |
| --- | --- |
| Allowed | None. Advisory. |
| Tolerated | None. Advisory. |
| Under review | The owner sees a softer note that governance has not decided yet. Never blocks. |
| Prohibited | The owner sees a warning and must confirm to continue. The asset shows as "Prohibited platform" on `/governance`, and "(prohibited)" on its governance page. |

The flag is worked out from the platform's current status. Changing a status updates the flag on every existing asset.

The **Blocking registration / Not blocking** button turns blocking on or off per platform. When it is on, registering an asset on that platform, or editing an asset to move it there, fails and nothing is saved. Blocking is off by default, because blocking pushes people to register nowhere. The status itself is advice, not enforcement.

Other controls:

- **Add platform** adds a custom one. Names must not already be in the list.
- **Retire** removes a platform from the selection lists. Existing assets keep it. A retired platform can no longer be changed, and there is no undo. "Other" cannot be retired.
- **Recent changes** shows the last 20 changes: what changed, who, through which channel, and when.

## Categories (`/governance/categories`)

A category is the area of work an asset serves (Finance, HR and people, and so on). Reach the page from the "Categories" link on `/governance`. Spec: [0014](../specifications/0014-categories-and-tags.md).

- **Add a category** adds a custom one. Names must not already be in the list.
- **Retire** hides a category from the selection lists. Existing assets keep it. "Other" cannot be retired.
- The page cannot rename a category or bring a retired one back.
- Changes are audited, but the page shows no change history. Tags are written by owners and are not managed here.

## Governance overview (`/governance`)

The page "All assets" lists every asset of every owner, newest first, with metadata only: title, type, category, platform, visibility (Private or Shared), lifecycle and last update. It shows no content. Spec: [0006](../specifications/0006-governance-view.md).

Filters, which apply as you change them:

- Visibility: All visibility, Private, Shared with teams.
- Lifecycle: All lifecycle states, Experimental, Retired.
- Platform and Category: include retired ones.
- Flag: All assets, or "Flagged: prohibited platform".

The list shows 50 assets a page. Use Previous and Next. A changed filter starts again at page 1.

## Asset page (`/governance/assets/:id`)

Select an asset to open it. The page shows:

- The owner, platform, visibility, lifecycle and creation date.
- **Asset history**: each recorded action, who did it, through which channel (for example web or MCP), when, which fields changed (names only, never values), and notes such as a confirmed platform warning or secret warning.
- **Redactions** and the **Content access log** in the side column.
- Either the reason form or, with an open grant, the content.

History is readable without a grant.

## Reading content

Content means revisions, access methods, prerequisites, notes, links and files. Without a grant you see none of it.

To read content:

1. Open the asset's governance page.
2. In the "Private content" panel, enter a **Reason for access** of at least 10 characters (at most 500). Example: a ticket reference.
3. Select "Open content for 15 minutes".

Rules ([ADR 0010](../adr/0010-governance-content-access.md), [spec 0006](../specifications/0006-governance-view.md)):

- A grant belongs to one administrator and one asset. A colleague's grant does not give you access.
- It lasts 15 minutes. The page clears the content when it expires. To read more, open a new grant with a new reason.
- The reason, who opened it and when are kept in an append-only log. The owner is not told, and cannot see the log.
- **End access now** ends your own grant at once. Any administrator can end a colleague's open grant with **End this access** in the log, for example when it was opened by mistake. An ended grant gives no content, download or redaction.
- The log shows for each grant: administrator, reason, opened and expiry times, when it was ended and by whom, and every read. A read is added each time the content is shown (once per page view) and each file download. A grant with no reads shows "Content not read".
- With a grant you can preview text files and download the current file revision. Older revisions are listed, but only the current one can be downloaded.
- The grant applies to every asset, shared or private, although the panel is titled "Private content".

## Redacting a leaked secret

If someone stored a password, key or token in an asset, an administrator with an open grant can remove it. Owners can do the same for their own assets. Spec: [0007](../specifications/0007-redaction.md).

How to use it: open a grant, then use "Redact a secret" under the content. Enter the **Secret to remove** and a **Reason** of at least 10 characters. The reason must not contain the secret.

What it does: it replaces every exact, case-sensitive occurrence with `[redacted:` and eight characters of a keyed fingerprint, then `]`. It does this in one step and cannot be undone. It rewrites:

- name, description, usage notes, notes on where it runs, link, connector address and data statement
- the content of every revision
- access method and prerequisite text
- text files, and file names
- tags that contain the secret (they are removed)
- the copies of these fields in the audit history

The page then shows how many replacements were made. The redactions list shows who, when, through which channel and how many. It never shows the secret or the reason. The record keeps a keyed fingerprint, not the secret.

What it cannot do:

- **It does not touch backups.** Earlier database backups, write-ahead logs, replicas, shipped logs and copies people already downloaded keep the secret.
- **PDF and zip files are not rewritten.** Only text is.
- It matches the exact text only. Variants, partial values and other assets are not changed.
- It does not make the secret safe. Revoke the secret at its provider.

What is refused:

- A secret shorter than 6 characters.
- A reason shorter than 10 characters, or one that contains the secret.
- A secret that is not found in the asset ("That text was not found in this asset."). Nothing is written.
- A rewrite that would push a field or file past its size limit. Nothing changes, and the message says what to shorten.
- Any attempt without an open grant.

Owners also get a warning, never a block, when they save text that looks like a credential ([spec 0009](../specifications/0009-secret-detection.md)). If they confirm, the history records the field and pattern names, never the value. You see this as a note in the asset history.

## Audit history

Idavoll records changes to teams, memberships, platforms, categories, assets and access tokens as a paper trail. Each entry holds the action, the actor, the channel and the time. It stores changed fields only, and leaves out content bodies and secrets. History tables cannot be updated or deleted, with one exception: redaction may rewrite them (see above). Grants, grant endings, content reads and redaction records are separate append-only tables.

What you can see in the product:

| Where | What |
| --- | --- |
| `/governance/assets/:id` | Asset history, content access log, redactions |
| `/governance/platforms` | The last 20 platform changes |

Team, membership and category history is recorded but has no screen. See [ADR 0006](../adr/0006-ash-for-governance-domains.md) for the design.

## MCP, tokens and connected apps

Assistants connect to Idavoll over MCP with a personal access token or an OAuth consent ([ADR 0008](../adr/0008-mcp-authentication.md), [ADR 0011](../adr/0011-oauth-authorisation-server-for-mcp.md)). Each person manages their own tokens and connected apps at `/tokens`. Administrators have no page to list or revoke other people's tokens, clients or consents. The MCP tools act as the signed-in person, so an administrator's token sees what that administrator sees through the ordinary pages, not other people's private assets.

## Usage counters

Idavoll counts views, opens, copies, downloads and assistant reads per asset and day. It stores no person, so nobody can tell who used what. Only the asset's owner sees the "Last 30 days" numbers, and Discover can order by "Most taken". Administrators get no extra view. Governance reads are logged in the content access log and are not counted. See [spec 0013](../specifications/0013-usage-counters.md).

## What administrators cannot do

- Read content without a grant, or read another administrator's grant as their own.
- Hide a grant from the log, or edit or delete it.
- Edit, retire, share or delete another person's asset. Only owners change assets. The one exception is redaction under a grant.
- Undo a redaction, or redact binary files.
- Create, promote, demote or disable accounts from the product.
- Rename or delete a team, rename a platform or category, or restore a retired one.
- See who used an asset, or see other people's tokens and connected apps.
- Make the owner see that governance opened their content.

## Operating checklist

- **Backups hold unredacted data.** Redaction rewrites live data only. Secure and expire backups accordingly ([Back up](../operations/deployment.md#back-up)).
- **Revoke leaked credentials at the source.** Redaction is clean-up, not a fix ([README](../../README.md#running-in-production)).
- **Run at `info` log level.** Debug query logs can contain request data. Production defaults to `info`.
- **No malware scanning.** Idavoll never opens or runs uploaded files. If your policy needs scanning, do it at the network edge ([README](../../README.md#running-in-production)).
- **Keep the administrator list short.** Check `IDAVOLL_BOOTSTRAP_ADMINS` and the `users.role` column from time to time.
- **Review the access log.** The grant log is the only oversight of administrators, because owners are not told.
- **Set the proxy and sign-in variables.** See `TRUSTED_PROXIES` and the sign-in notes in [deployment hardening](../security/deployment-hardening.md).
