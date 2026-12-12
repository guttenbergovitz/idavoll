# Asset contribution, storage and access

Status: **Proposed**. Nothing here is implemented. Research date 2026-12-10. Derived from Amendment 1 of `../product/charter.md`.

Purpose: define how people contribute assets and, more importantly, how other people then use them. A catalogue entry alone does not deliver value. The unit of value is "a colleague found it and could use it".

## 1. Independent concepts

These are five separate concepts. A schema or API that merges any two of them should be challenged.

| Concept | Question it answers | Examples |
| --- | --- | --- |
| Asset type | What is it for the user? | web app, script, bot, snippet, prompt, LLM artifact, MCP server, automation, internal API, browser extension, dataset, document |
| Registration method | How did it enter Idavoll? | web form, snippet paste, file upload, external URL, repository reference or import, MCP, REST API, external discovery |
| Source representation | What does Idavoll hold that describes the content? | none (metadata only), inline text, uploaded artifact, external URL, repository reference |
| Storage mechanism | Where do the bytes live? | PostgreSQL (inline text, small artifacts), external only |
| Execution environment | Where does it run, if anywhere? | none, external web host, a chat platform, a workflow platform, the user's own machine |

Rules:

- Registration method is provenance, not a property of the asset. One asset can be registered by web form and later updated through the API.
- Idavoll has no execution environment of its own and never will in the MVP. "Execution environment" is a documented fact about the asset, not something Idavoll provides.
- Source representation and storage are decoupled so that a snippet can be inline today and an object-store blob later without changing asset semantics.
- Provider-specific features (a Custom GPT, a Claude Project, a Copilot Studio agent) are not asset types. They are external references with an access method and documented prerequisites. Reason in section 4.

## 2. Contribution methods in the first MVP

| Method | What the contributor provides | Needs repo, deployment, AI assistant or engineering knowledge? |
| --- | --- | --- |
| Manual web registration | Name, purpose, type, how to use, access requirements, link or none | No |
| Direct snippet submission | Pasted text (script, prompt, query, config) with a title and usage notes | No |
| External reference | URL of something hosted elsewhere plus usage and access notes | No |
| MCP registration | The same metadata, submitted by an assistant on the user's behalf | No (the assistant is optional) |

Deferred, designed for but not built in the MVP: file and artifact upload, repository import, REST registration for third parties, external discovery integrations. REST is the same domain service the web and MCP use and is added when a client needs it.

All methods go through one domain service. Each records its registration method as provenance on the audit event.

## 3. How users access and use a shared asset

This is the part a catalogue cannot skip. The access mechanism differs per kind of asset, so it is modelled as data on the asset: an ordered list of *access methods* the owner documents, plus *prerequisites* the viewer must satisfy.

### 3.1 Access methods (proposed vocabulary)

| Access method | What the viewer does | Typical assets |
| --- | --- | --- |
| Open link | Follows a URL to an externally hosted application, page or chat | web apps, internal apps, hosted bots, dashboards |
| Copy content | Copies inline text from Idavoll | snippets, prompts, queries, config |
| Download | Downloads a stored file | scripts, documents, templates, installers (later: uploads) |
| Follow instructions | Reads the owner's steps, for example "install the extension from X", "import this flow" | browser extensions, automations, desktop tools |
| Connect | Copies connection details | MCP servers, internal APIs |
| Join or invite | Opens an invite link or channel | chat bots |
| Request access | Asks the owner or a named group for access to something Idavoll does not control | anything gated by licence, role or group |

Idavoll displays these on the asset page and card. It does not run, proxy or install anything.

### 3.2 Prerequisites on the card

Evidence that access depends on more than a link (sources in section 6):

- **Licence or seat.** Microsoft Copilot Studio agents can only be shared with users who have a per-user licence.
- **Identity and group.** Claude Projects on Team and Enterprise plans are shared with the organisation, invited people or, on Enterprise, groups. Copilot Studio shares with users, security groups or the whole organisation.
- **Connection credentials.** Copilot Studio documents that connections are tied to each agent user's identity, so an agent can work for its maker and fail for everyone else.
- **Admin switches.** Claude organisation owners can turn project sharing off.

So an asset documents *access requirements* as structured data: required platform or account, licence or seat, group or role, network location (for example VPN), and free-text notes. The charter already requires access requirements on the card (sec. 11). Structured entries let search answer "what can I actually use".

### 3.3 Access control: two separate layers

| Layer | Controlled by | Idavoll's role |
| --- | --- | --- |
| Who can see and retrieve the entry and any stored content | Idavoll | Enforces visibility. First MVP: private or shared with named teams. |
| Who can use the underlying application, bot or artifact | The hosting platform | Documents the requirement and offers "Request access". Does not enforce. |

Idavoll never claims to grant access it does not control. Planned: a "Request access" action that notifies the owner without provisioning anything. Not built yet: the `request_access` kind exists in the data model, but the forms and MCP do not create it, the asset page has no such button and Idavoll sends no notifications (checked 2026-12-12). Today the asset page names the owner to ask.

### 3.4 Usage signals

Outside the request path, with nothing mandatory:

- First-party, lightweight events Idavoll can observe itself: asset viewed, access method opened, content copied, file downloaded. These feed reuse metrics and show owners that their work is used. Implemented as counts only (spec 0013).
- Optional external usage analytics through integrations (a gateway, an IdP log, a tool such as Menagerai). Ingested later as observed facts with a source. Not required for the MVP.

"Access method opened" is recorded when the user clicks inside Idavoll. It does not mean the application was used successfully. The UI and metrics must say "opens", not "users".

## 4. Provider volatility

OpenAI's help page states that Custom GPTs are being retired in favour of plugins, with standard retirement scheduled for 2026-12-11 and new GPT creation already ended for affected Enterprise workspaces. A model that made "Custom GPT" a first-class asset type would be obsolete on arrival.

Decision proposed: LLM artifacts are registered as ordinary assets. The type is generic (prompt, agent, assistant, project), the content is inline text or an external reference, and the platform is a documented prerequisite, not a code path. Idavoll contains no provider-specific logic, which also keeps it independent of Claude, OpenAI and Microsoft.

## 5. Storage and untrusted content

No additional infrastructure beyond PostgreSQL and Oban.

### 5.1 Storage (proposed)

- Inline text (snippets, prompts, notes) is stored in PostgreSQL with a size limit.
- Uploaded artifacts, when added, are stored in PostgreSQL (`bytea`) under a small size limit behind a storage behaviour, so an object store can replace it later without changing callers. Ceiling: large files and many versions will bloat the database. Upgrade path: a file or object-store backend when a real limit is hit.
- External references store only the URL and descriptive metadata. Idavoll does not fetch or mirror them in the MVP.

### 5.2 Versioning

- Internally stored content is versioned: each edit creates an `AssetVersion` with who, when and a content hash. Older versions stay readable by owners.
- External references carry a declared version string only, since Idavoll cannot see what changes behind the URL.

### 5.3 Untrusted content rules (proposed, to be covered by the threat model)

- Idavoll never executes uploaded or submitted content, and has no mandatory execution environment.
- Render text as text. Never render user HTML, SVG or Markdown with raw HTML inline on the Idavoll origin.
- Serve downloads with `Content-Disposition: attachment`, `X-Content-Type-Options: nosniff` and a restrictive `Content-Security-Policy`. Do not trust uploaded content types.
- Enforce size, count and type limits. Record a SHA-256 hash with every stored artifact.
- External URLs are untrusted: validate scheme (http and https only), show the destination host, never fetch them server-side without SSRF protection (blocklist of internal ranges, redirects, DNS rebinding).
- Metadata and snippets can carry prompt injection aimed at assistants that read them through MCP or the API. Responses mark user-authored text as data and bound its length.
- Optional malware scanning is an integration, not a built-in feature.

## 6. Sources

- OpenAI, "Creating a GPT": https://help.openai.com/en/articles/8554397-creating-a-gpt (retirement notice, sharing and workspace limits).
- Anthropic, "Project visibility and sharing": https://support.claude.com/en/articles/9519189-project-visibility-and-sharing (organisation, invite and group sharing; owners can disable sharing).
- Microsoft, "Share agents with other users": https://learn.microsoft.com/en-us/microsoft-copilot-studio/admin-share-bots (per-user licence, security groups, identity-bound connections).
- GitHub Docs, "Collaborating with others using GitHub Copilot Spaces": https://docs.github.com/en/copilot/how-tos/copilot-on-github/customize-copilot/copilot-spaces/collaborate-with-others (organisation and personal sharing, roles, link sharing).
- Microsoft, "Share a canvas app with your organization": https://learn.microsoft.com/en-us/power-apps/maker/canvas-apps/share-app, and "Security in Microsoft Dataverse": https://learn.microsoft.com/en-us/power-platform/admin/wp-security (users and security groups, Dataverse roles).
- Microsoft, "Guide to cloud flow sharing and permissions": https://learn.microsoft.com/en-us/power-automate/guide-to-cloud-flow-sharing-permissions, and "Manage shared flows with users outside an environment": https://learn.microsoft.com/en-us/power-automate/manage-shared-flows-with-users-outside-environment (co-owner and run-only, own connections, environment membership).
- Slack Help Center, "Manage app approval for your workspace": https://slack.com/help/articles/222386767-Manage-app-approval-for-your-workspace, and "Add apps to your Slack workspace": https://slack.com/help/articles/202035138 (approval, requests, restricted apps).
- Microsoft, "Manage custom app policies and settings": https://learn.microsoft.com/en-us/microsoftteams/teams-custom-app-policies-and-settings, and "Overview of app policies": https://learn.microsoft.com/en-us/microsoftteams/app-policies (custom app upload and admin approval).

## 7. Remaining platforms (checked 2026-12-12, bead `idavoll-cqa`)

Gemini Gems, Zapier and n8n were checked for the use guides in spec 0011 (sources there). The remaining platforms were read from vendor documentation on 2026-12-12:

| Platform | How a colleague gets it | What gates access | Fits as |
| --- | --- | --- | --- |
| GitHub Copilot Spaces | Organisation-owned spaces are shared with members, teams or a base role (viewer, editor, admin). Personal spaces can be shared with users or with anyone who has the link. Viewers only see the sources they can already reach. | GitHub organisation membership, Copilot access, access to the repositories the space draws on. | Open link. Prerequisites: account, group. |
| Power Apps (canvas apps) | The maker shares the app with users or an Entra ID security group, as user or co-owner. | A Power Apps licence that matches the app, Dataverse security roles for Dataverse data, and access to the app's connections and data. | Open link. Prerequisites: licence, group. |
| Power Automate (cloud flows) | Shared as co-owner (edit) or run-only user, or exported as a package that the colleague imports into their own environment. | Environment membership (required since June 2025), and connections: run-only users may have to bring their own connection. | Open link, or Download for an exported package. Prerequisites: group, account. |
| Slack apps and bots | A member installs or adds the app. When the workspace requires app approval, the member requests it and a workspace owner approves it. Restricted apps cannot be requested. | Workspace or organisation app approval. | Join or invite, or Follow instructions. Prerequisite: other ("needs admin approval"). |
| Microsoft Teams apps and bots | A custom app is uploaded by a user if the setup policy allows it, or submitted to the organisation's catalogue for admin approval. | Teams app permission and setup policies set by the admin. | Join or invite, or Follow instructions. Prerequisite: other ("needs admin approval"). |

Conclusions:

- **Access methods.** The seven access methods in section 3.1 cover every platform checked. No new method is needed. Power Automate's two routes, run the shared flow or import a copy, map to Open link and Download.
- **Licence, group and account.** These prerequisite kinds cover the Microsoft and GitHub cases. Power Platform environment membership and Copilot Spaces organisation membership are both "group".
- **Admin approval is a recurring gate without its own kind.** Slack app approval, Teams app policies, Claude's switch for project sharing and Gemini's Drive sharing rules all mean "an administrator must allow this first". Today the owner records it as `other`, which search cannot tell apart from anything else. Proposed: add an `admin_approval` prerequisite kind when an owner or a search use case needs to filter on it. Until then `other` with a clear description is enough.
- **Own connections.** Zapier, Make, n8n and Power Automate (run-only, "Provided by run-only user") all make the colleague connect their own accounts. That is an `account` prerequisite. The use guides already tell the user to connect their own accounts.
- **Platforms.** Power Apps, Power Automate, GitHub, Slack and Teams are not in the default platform list. Administrators can add them (ADR 0012). They have no vendor-specific use guide yet, so the general guide applies.

## 8. Open questions

- Is "Request access" a notification only in the MVP, or does it need a tracked request with status?
- Which access requirement fields are structured and which are free text? Start minimal and let usage show what to structure.
- ~~Is a first-party "opens" counter acceptable to the organisation's privacy rules?~~ Decided 2026-12-11 (spec 0013): Idavoll keeps counts per asset, kind and day and never records who. A counter that records who would need the organisation's agreement first.
- Where does the line sit between an MCP server asset that documents "Connect" details and Idavoll handing out credentials? Proposed: it never stores or issues secrets.
- Maximum artifact size and allowed types for the later upload method.
