# Spec 0011: Platforms, skills and guided use

- Status: draft (owner approved the design on 2026-12-11)
- Source: charter Amendment 1 (enablement first); owner brainstorm on usability for non-technical users; follows specs 0003 (sharing), 0006 (governance view) and 0010 (uploads)
- ADR: 0012 (platform allow-list)
- Beads: idavoll-9r0 (step 1), idavoll-0sl (step 2), idavoll-40f (step 3), idavoll-aqt (step 4)

## Scope

In: a `platform` on every asset and an administrator-managed status for each platform; skills (zip with `SKILL.md`) and agents as asset types; per type and platform step-by-step instructions for getting an asset into use; a download button; a guided registration flow that needs no technical vocabulary; MCP and connector assets with their access details.
Out: hosting or running anything, a Claude Code plugin marketplace, full risk classification (the platform status is only its first signal), automatic installation into a vendor product, scanning the content of a skill beyond spec 0009.

## 1. Platform

Acceptance criteria:

1. A `Platform` resource (Ash) with a stable `key`, `name`, `status` (`allowed`, `tolerated`, `review`, `prohibited`), `block_registration` (boolean, default false) and `builtin` (boolean). Business actions only: `add`, `set_status`, `set_blocking`, `retire`. No generic update.
2. A built-in list is seeded by a migration: Claude, ChatGPT, Gemini, Microsoft Copilot, Bolt, Lovable, Replit, Zapier, Make, n8n, Idavoll itself (for stored files), and `other`. All built-in platforms start as `tolerated`; `other` and any platform added by an administrator start as `review`.
3. Only governance administrators can change a platform. Every change is audited with actor and channel (paper trail).
4. An asset has a required `platform` (reference). Existing assets are migrated to `other` unless their execution environment says otherwise, and the migration is reversible.

## 2. Registration behaviour

1. Registering or editing on a platform with status `prohibited` shows a warning that names the platform and says the asset will be flagged for governance. The owner can continue (a confirmation, as in spec 0009) unless `block_registration` is true, in which case the action fails with a clear error and nothing is saved.
2. A platform with status `review` shows a softer note that governance has not decided yet. It never blocks.
3. The confirmation is recorded in the paper trail details (`platform_warning_confirmed`, with the platform key). MCP follows the same rule with a `confirm_platform_risk` argument and an instruction to ask the user first.
4. The governance index can filter by platform and by flagged (registered on a prohibited platform). Changing a platform's status re-evaluates the flag for existing assets; the flag is derived, never stored per asset.

## 3. Asset types

1. Add `skill` and `agent` to the asset types. `llm_artifact`, `bot`, `mcp_server`, `web_app` and the others remain.
2. A type and platform together choose how the asset is held:
   - **Held by Idavoll:** skill, script, snippet, prompt, document (inline text or a stored file, spec 0010).
   - **Referenced only:** everything that lives on a vendor platform (artifact, custom GPT, Gem, Copilot agent, Bolt or Lovable app, Claude project). The asset stores a link, an owner and the instructions for getting access.
   - **Connector or MCP server:** referenced, plus the endpoint URL, the authentication method (`none`, `oauth`, `token`, `other`) and a plain statement of what data it touches.
3. The registration form adapts to this choice (see section 5). Validation follows the choice, for example a referenced asset must have an `http` or `https` link and a held asset must have content or a file.

## 4. Skills

1. A skill is one `.zip` upload (spec 0010 limits apply) whose root contains `SKILL.md` or a single top-level folder containing it. Validation reads only the zip's central directory and `SKILL.md`; the archive is never unpacked to disk and no file inside it is executed.
2. `SKILL.md` must start with front matter that has a `name` and a `description`. The asset title and summary are pre-filled from them and remain editable.
3. Limits for validation: entry count, total uncompressed size and compression ratio are capped (zip bomb defence), and entries with absolute paths or `..` are rejected. The limits are documented constants with tests.
4. The `SKILL.md` text is shown as an escaped preview on the asset page and goes through the spec 0009 secret scan together with other text files in the archive that are small enough to read.
5. MCP: `get_asset` returns the skill's `name`, `description` and file listing (as untrusted `user_content`); `get_asset_content` returns `SKILL.md` text. Binary parts are never returned.

## 5. Guided use and registration

1. Registration asks first "What is it?" with plain-language choices (a skill, a prompt, an app or agent on another platform, a script, a connector, something else) and "Where does it live?" (the platform). Only the fields that matter for that combination follow. Jargon such as "asset type" or "execution environment" does not appear in this flow.
2. Each asset page shows a **How to use it** panel built from a step template chosen by type and platform, filled with the asset's own details (link, file name, endpoint). The owner's own usage notes appear below it. If no template exists for a combination, a generic template is used.
3. Held assets show a **Download** button (existing download endpoint). Referenced assets show an **Open** link that leaves the application with `rel="noopener noreferrer"`.
4. Templates are data in the repository (one module with a function per combination), written in plain language and reviewed against the vendor's current documentation before release, because vendor screens change. Each template carries a `verified_on` date and the page shows it, so stale guidance is visible.
5. Where it is possible, an assistant connected over MCP can explain the same steps: `get_asset` includes `how_to_use` (the rendered template text).

## 6. Security and governance

1. The platform status is advisory except for `block_registration`. It is never a substitute for a policy engine (a later phase).
2. Links to vendor platforms are untrusted input: `http` and `https` only, no credentials in the URL, shown as text with the host visible.
3. Skills and files are served as attachments only (spec 0010). Nothing from a skill archive is rendered as HTML.
4. Platform changes and registrations on prohibited platforms are visible in the governance history.

## 7. Tests that must exist

1. Platform actions: only administrators change status; the migration seeds the built-in list with the specified statuses; blocking fails the registration with nothing saved.
2. Warning and confirmation on prohibited platforms in the web and in MCP; the flag follows a status change; the governance filter works.
3. Skill validation: valid zip, missing `SKILL.md`, missing front matter, path traversal entry, zip bomb ratio, oversized listing; nothing is written to disk.
4. Registration flow: plain-language choices produce the right fields; referenced assets reject non-http links.
5. How-to-use panel: correct template per combination, fallback, `verified_on` shown; Download and Open links present.
6. MCP: skill metadata and `SKILL.md` text returned as untrusted content; `how_to_use` present.

## 8. Order of work

1. Platform resource, seeds, asset reference, registration warning and block, governance filter.
2. Skill and agent types with archive validation.
3. Guided registration and the How to use panel with templates.
4. Connector and MCP server fields.

Each step is a bead and ships on its own.

## Implementation notes: step 2 (skills and agents)

Implemented in `Idavoll.Catalogue.SkillArchive` (own central-directory reader), `Changes.ValidateSkill`, the skill panel on the asset page and the MCP additions. Tests: `test/idavoll/catalogue/skill_archive_test.exs`, `test/idavoll/catalogue_skills_test.exs`, `test/idavoll_web/live/skill_upload_live_test.exs`, `test/idavoll_web/mcp/mcp_skill_test.exs`.

Limits (constants in `SkillArchive`): 500 entries, 50 MB uncompressed in total, compression ratio 100:1 (checked above 1 MB expanded), paths up to 255 bytes, `SKILL.md` up to 256 KB, front matter up to 8 KB. Declared sizes are not trusted: inflating stops at the declared size and the CRC must match. Zip64, encryption, duplicate paths, absolute paths, backslashes and `..` are refused.

Deviations and additions:

- Only a skill stored as a file is validated. A skill pasted as text or held as a link is not.
- The front matter reader handles flat `key: value` lines, quotes and `>`/`|` blocks, not full YAML, to avoid alias bombs.
- The secret scan covers `SKILL.md` and up to 50 text files of at most 64 KB (1 MB in total); other members are not read.
- The archive is parsed again on each asset page view and MCP read (at most 5 MB, one small inflate). Storing the parsed metadata is a later optimisation.
- `agent` is a plain type; it has no archive rules yet.
- The existing type `llm_artifact` is now labelled "AI assistant on another platform" to tell it apart from "Agent".

## Implementation notes: step 3 (guided registration and How to use it)

Implemented in `Idavoll.Catalogue.UseGuide` (templates as one function clause per combination), the panel in `AssetLive`, `how_to_use` in the MCP `get_asset` response and the "What is it?" chooser in `RegisterLive`. Tests: `test/idavoll/catalogue/use_guide_test.exs`, `test/idavoll_web/live/guided_registration_live_test.exs` and `test/idavoll_web/mcp/mcp_skill_test.exs`.

Checked against vendor documentation:

| Template | Checked | Source |
| --- | --- | --- |
| Skill on Claude (upload a zip) | 2026-12-11 | [Claude Help Center, Use skills in Claude](https://support.claude.com/en/articles/12512180-using-skills-in-claude) |
| Link on ChatGPT (incl. the retirement of custom GPTs on 11 December 2026) | 2026-12-12 | [OpenAI Help Center, Sharing and publishing GPTs](https://help.openai.com/en/articles/8798878-sharing-and-publishing-gpts) |
| Link on Gemini (shared Gems, Drive sharing rules, move to skills) | 2026-12-12 | [Gemini Help, Share a Gem](https://support.google.com/gemini/answer/16504957), [Workspace Admin, Turn Gem sharing on or off](https://knowledge.workspace.google.com/admin/generative-ai/gemini-app/turn-gem-sharing-on-or-off) |
| Link on Microsoft Copilot (shared agents, licence, SharePoint knowledge) | 2026-12-12 | [Microsoft Support, How to share your agent](https://support.microsoft.com/en-us/microsoft-365-copilot/how-to-share-your-agent), [Copilot Studio, Share agents with other users](https://learn.microsoft.com/microsoft-copilot-studio/admin-share-bots) |
| Link on Bolt (site vs project, invites) | 2026-12-12 | [Bolt Help Center, Share and collaborate](https://support.bolt.new/collaboration), [Sharing issues](https://support.bolt.new/troubleshooting/sharing-issues) |
| Link on Lovable (who can visit, project invites) | 2026-12-12 | [Lovable Docs, Share a project](https://docs.lovable.dev/features/share-project), [Control who can visit your published app](https://docs.lovable.dev/features/website-access) |
| Link on Replit (published access, preview links) | 2026-12-12 | [Replit Docs, Who can access your app](https://docs.replit.com/features/publishing/private-deployments), [Publish your app](https://docs.replit.com/build/publish-your-app) |
| Link on Zapier (shared Zap templates) | 2026-12-12 | [Zapier Help Center, Share a template of your Zap](https://help.zapier.com/hc/en-us/articles/8496292155405) |
| Link on Make (public scenario pages, copies) | 2026-12-12 | [Make Help Center, Scenario sharing](https://help.make.com/scenario-sharing) |
| Link or workflow file on n8n (projects, Import from File) | 2026-12-12 | [n8n Docs, Share with others](https://docs.n8n.io/build/manage-workflows/share-with-others), [Export and import](https://docs.n8n.io/build/manage-workflows/export-and-import) |

The 2026-12-12 checks read the vendors' official help pages through a web search and their summaries, not every page in full, and none was tried in the vendor's product. Steps that depend on an organisation's settings say so and point to the right administrator. Everything else (prompts, pasted text, other files, connectors, links on other platforms) stays general guidance, and the page says so.

Deviations:

- "What is it?" is a row of shortcuts above the form, with nothing selected at first. Until the owner chooses, the full form is shown as before, so existing flows and tests keep working. Choosing a kind fixes the type, how it is added and where it runs, hides those fields and submits them as hidden inputs. "Something else" brings the full form back.
- The edit form follows the same rules through `IdavollWeb.AssetFieldRules` (bead `idavoll-2be.28`): no environment question for types where it is implied, a link only where it fits or exists, no language for prompts. Hidden fields are not submitted, so their stored values stay.
- Templates only fill in the platform name. The link, file name and owner notes are shown by other parts of the page, so no owner text enters the steps (also over MCP).
- Download and Open already existed: Open leaves with `rel="noopener noreferrer"` and shows the host.
- Connector and MCP server fields (endpoint, authentication, data touched) belong to step 4 (`idavoll-aqt`); the connector template is general until then.

## Implementation notes: step 4 (connectors and MCP servers)

Implemented as three asset fields: `endpoint_url`, `auth_method` (`none`, `oauth`, `token`, `other`) and `data_touched`, with `ConnectorDetails` (all three required for the type `mcp_server`, on registration and on edits), `HttpUrl` on the address and a secret scan of the address and the data statement. The database repeats the scheme and sign-in checks. The Connector panel is `IdavollWeb.ConnectorComponents`. Tests: `test/idavoll/catalogue_connectors_test.exs`, `test/idavoll_web/mcp/mcp_connector_test.exs` and the connector cases in `guided_registration_live_test.exs` and `use_guide_test.exs`.

Deviations and additions:

- The address is separate from the asset's link. The link (the connector's page or documentation) is optional; a connector without one is registered with source kind `none` through "Describe it".
- `HttpUrl` now also refuses a user name or password in any link (spec section 6, point 2). The database check stays at the scheme.
- Install instructions are the existing "How do people use it?" notes.
- The address is shown as escaped text, not as a link, because it is an API address rather than a page.
- Over MCP the address and the data statement are untrusted `user_content`; `how_to_use` is server-written and only names the sign-in method.

## 9. Open points

- The exact installation steps per vendor are not written down here on purpose; they are verified against current vendor documentation when the templates are written (step 3).
- Whether claude.ai and Claude Desktop can install a skill from a downloaded zip in the way the template describes is confirmed during that review, and the template says "check with your IT team" where a vendor depends on an organisation setting.
