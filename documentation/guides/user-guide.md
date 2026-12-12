# Idavoll user guide

Idavoll is a catalogue of small tools that colleagues made and chose to share: snippets, prompts, scripts, links, files, AI skills and connectors. You can register your own, share it with your teams, and find what others shared before you build something again.

This guide covers the web pages. To use Idavoll from an AI assistant, see [the assistant guide](mcp.md).

## What Idavoll does not do

- It does not run anything. A snippet, script or file is stored and shown as text. Nobody and nothing executes it inside Idavoll.
- It does not host or install anything. A link opens the thing where it lives. A download gives you the file as the owner uploaded it.
- It cannot give you access to another platform. If a link opens a page that says you have no access, ask the owner shown on the asset page to add you there.
- It does not review assets. Every asset page carries a "Not reviewed" label.

## 1. Sign in

1. Open Idavoll and choose **Sign in** in the header.
2. Choose **Continue with** your organisation's provider and sign in with your work account.

If the page says single sign-on is not configured, ask your administrator. To leave, choose **Sign out** in the header.

The header has **Discover**, **My Apps**, **Register**, **My Team** and your name. Your name opens the page for [assistant tokens](#9-personal-access-tokens).

## 2. Register an asset

Choose **Register** in the header. The page is called "Share something you made". A new asset is private. Only you can see it until you [share it](#5-share-with-teams).

### Step 1: say what it is

Under **What is it?** pick one. Your choice decides which fields the form shows.

| Choice | Use it for | How you add it |
| --- | --- | --- |
| A skill | A zip with a `SKILL.md` that teaches an AI assistant a task | Upload a file |
| A prompt | Text you paste into an AI assistant | Paste text |
| An app or agent on another platform | Something built in Claude, ChatGPT, Gemini, Copilot or a similar tool | Link |
| A script | Code someone runs on their own computer | Paste text |
| A connector | Lets an assistant reach a tool or data, for example an MCP server | Describe it, with a connector address |
| Something else | Anything that does not fit above | You choose |

If you pick **Something else**, a second question appears: **How do you want to add it?** The choices are **Describe it**, **Paste a snippet**, **Upload a file** and **Link something**. You then also choose the kind of thing (see the list below) and **Where does it run?**.

Kinds you can choose under **What kind of thing is it?**: Web app, Script, Snippet, Prompt, Skill, Agent, AI assistant on another platform, Bot, MCP server, Automation, Internal API, Browser extension, Dataset, Document, Other.

### Step 2: fill in the form

| Field | Required | Notes |
| --- | --- | --- |
| Name | Yes | 3 to 120 characters. Idavoll lists similar assets you can already see while you type. |
| What is it for? | Yes | 3 to 500 characters. For a skill you can leave it empty and Idavoll takes it from `SKILL.md`. |
| Language | No | Only for pasted snippets, not prompts. Plain text, Elixir, JavaScript, HTML, JSON, Bash, Python, SQL, YAML or Markdown. It only affects colouring. |
| Snippet or Prompt | Yes, when pasting | Up to 64 KiB. |
| File | Yes, when uploading | See [Files](#files). |
| Link | Yes for "An app or agent on another platform" and "Link something". Optional elsewhere | Must start with `http://` or `https://` and contain no user name or password. |
| Where does it run? | Only under "Something else" | For example "A website or hosted app" or "The user's own computer". |
| Where does it live? | No | The platform, such as Claude or n8n. The default is "Not sure". It decides which steps appear in [How to use it](#7-the-asset-page). |
| What area of work is it for? | Yes, preselected | The category. The default is "Other". |
| Tags | No | See [Category and tags](#category-tags-and-platform). |
| How do people use it? | No | Free notes for people who find it. Up to 4000 characters. |
| What do they need first? | No | One item per line. The first 10 lines are kept. |

Choose **Register**. Idavoll opens the new asset page and says "Registered. Only you can see it until you share it."

### Files

You can upload one file of up to 5 MB.

- Allowed types: text (`.txt`, `.md`, `.csv`, `.json`, `.yaml`, `.yml`, `.html`, `.js`, `.py`, `.sh`), `.pdf` and `.zip`.
- Idavoll decides the type from the content, not only the extension. A text file must be valid UTF-8. A `.pdf` must be a real PDF and a `.zip` a real zip.
- Programs and other executable files are refused.
- Idavoll never opens or runs the file.

### Skill zips

Choose **A skill** and upload one `.zip`. Idavoll reads it without unpacking it and refuses it when:

- there is no `SKILL.md` at the top level or in the only top-level folder;
- `SKILL.md` has no front matter (the lines between `---` at the start) with a `name` and a `description`;
- the zip has more than 500 entries, expands to more than 50 MB, or compresses suspiciously well;
- the zip is encrypted, damaged, or contains an unsafe file path or the same path twice;
- `SKILL.md` is larger than 256 KB.

If you leave **Name** or **What is it for?** empty, Idavoll fills them from `SKILL.md`. The asset page later shows the skill name, its description, the list of files and `SKILL.md`. Details are in [spec 0011](../specifications/0011-platforms-skills-and-guided-use.md).

### Connectors

For **A connector** (or the kind "MCP server") three fields are required:

| Field | What to enter |
| --- | --- |
| Connector address | The `https://` address of the connector. |
| How do people sign in? | No sign-in, Sign in with the organisation account, A token the owner hands out, or Something else, ask the owner. |
| What data can it reach? | Plain words, for example "Reads the shared sales sheet. Cannot change anything." |

### Category, tags and platform

- **What area of work is it for?** lists the categories your governance team maintains. It drives the area filter in Discover.
- **Tags** are separated by commas. You can add up to 10. Idavoll turns them into lower case, replaces spaces with `-`, and keeps only letters, digits and `-`. Each tag needs 2 to 30 characters. Tags already in use are listed under the field. See [spec 0014](../specifications/0014-categories-and-tags.md).
- If you pick a platform that is **still being reviewed**, a note says the rules may change. You can register anyway.
- If your governance team **prohibits** the platform, a panel says "{platform} is a prohibited platform". You can still save it with **Save anyway**, and governance will see it. Choose **Edit** to pick another platform instead.

### If Idavoll finds a secret

Idavoll checks what you type for text that looks like a credential: cloud keys, tokens, private key blocks, and lines such as `password = ...`. It checks names, descriptions, notes, links, tags, prerequisites, pasted text, and the text inside uploads and skill zips.

A panel titled "This looks like it contains a secret" lists the field and the kind of pattern. It never shows the matched text. You have two choices:

- **Edit** closes the panel so you can remove the secret and register again. This is the right choice almost every time.
- **Save anyway** saves it as it is. Anyone you share the asset with can read it, and the warning is recorded in the asset's history.

If a real key was in the text, revoke it at the provider as well. Removing it from Idavoll does not make it safe again. If you saved a secret by mistake, the owner can remove it later with **Redact a secret** on the asset page. See [Redact a secret](#redact-a-secret). The checks are described in [spec 0009](../specifications/0009-secret-detection.md).

## 3. My Apps

**My Apps** lists everything you registered, newest first. Each row shows the name, the summary, the kind, **Private** or **Shared**, and the last change date. Retired assets stay in the list with a **Retired** label and a struck-through name. Choose a row to open the asset page.

## 4. Edit an asset and revisions

Open the asset from My Apps and choose **Edit**. Only the owner sees this button. A retired asset cannot be edited.

The edit page has separate parts:

| Part | Button | What it changes |
| --- | --- | --- |
| Details: name, purpose, kind, language, link, connector fields, where it runs, platform, area of work, tags, notes, prerequisites | **Save details** | The details. It does not create a revision. |
| Content, for pasted text | **Save as new revision** | The text. It creates a new revision. |
| File, for uploaded files | **Save as new revision** | The file. It creates a new revision. A skill zip is checked again. |

The same secret and platform warnings appear when you save.

A revision is a numbered, unchangeable copy of the content. Saving new content never overwrites an earlier revision. The page says which number the next save will have.

As the owner you can see older revisions. When an asset has more than one revision, the asset page shows a **Revisions** list in the side column. Choose one to view that revision. Its **Download** button gives you that revision. Everyone you shared the asset with sees the latest revision only.

Downloads:

- **Download** on pasted text gives a `.txt` file named after the asset and revision.
- **Download** on an uploaded file gives the file exactly as it was uploaded, with its name, type, size and SHA-256 checksum shown on the page.
- Downloads are limited to 30 a minute per person.

## 5. Share with teams

On your own asset page, the side column has **Share with**, with one checkbox per team you belong to.

1. Tick the teams.
2. Choose **Save sharing**.

To make the asset private again, untick every team and choose **Save sharing**.

What "shared" means:

- Members of those teams find the asset in **Discover** and can open its page.
- They can read it, copy or download it, and open its link. They cannot edit, share or retire it.
- They do not see the usage numbers.
- You can share only with teams you belong to. If you belong to none, the box links to the teams page (**My Team** in the header). A governance administrator creates teams, and team maintainers add and remove members by email address. A person can be added only after they have signed in once.
- Governance administrators can see that the asset exists, with its title, owner and status, even when it is private. They can read its content only through a recorded, time-limited access request. See [spec 0006](../specifications/0006-governance-view.md).

## 6. Discover

**Discover** ("What colleagues share") lists assets shared with your teams. Retired assets do not appear.

| Control | What it does |
| --- | --- |
| Search | Finds words in the name and the purpose. It takes up to five words, and each word must appear. It ignores case. It does not rank results or correct typos. |
| All kinds | Limits the list to one kind, for example Prompt or Skill. |
| All areas | Limits the list to one area of work (category). |
| Newest / Most taken | "Newest" sorts by last change. "Most taken" sorts by opens, copies, downloads and assistant reads in the last 30 days. |
| Tags | A tag on an asset page or card links to Discover filtered by it. A "Tagged ..." line appears with **Clear**. |

The page shows up to 60 results. A card shows the kind, name, purpose, up to four tags, owner, last change date and, when there are any, "N opens". The label at the bottom right says **Copy**, **Open** or **Read how to use**, depending on how you get it.

If nothing matches, try other words or register it yourself.

## 7. The asset page

**How to use it** comes first. It is a short numbered list written for the kind of asset and its platform. For example, a skill for Claude says to download the zip, keep it zipped and upload it under Customize, then Skills. A prompt says to copy it and paste it into your assistant.

Under the steps you see either "Checked on {date} against {source}. Vendor screens change." or "General guidance, not checked against a vendor screen". Vendor menus change, so ask your IT team if a step does not match what you see. The steps never contain text written by the owner.

Other parts of the page:

| Part | What it shows |
| --- | --- |
| Header | Kind, name, purpose, owner, **Private** or **Shared**, state, tags and the "Not reviewed" label. |
| Connector | Address, how people sign in, and what data it can reach. Read this before you connect it. |
| Snippet or File | The text with **Copy** and **Download**, or the file's details with **Download** and a preview of text files (cut at 200 KB). Skills also show their name, description, file list and `SKILL.md`. |
| Where it lives | **Open** opens the link in a new tab, with the host name shown next to it so you can see where it goes. |
| Notes from the owner | The owner's "How do people use it?" text. |
| Side column | Category, platform, "Runs in", and **You will need**, the owner's prerequisites. |

### How you get an asset

Idavoll gives each asset one way in, based on how it was added:

| Added as | You get |
| --- | --- |
| Pasted text | **Copy** and **Download** |
| Uploaded file | **Download** |
| Link | **Open** |
| Description only | Nothing to open or download. Read the notes and ask the owner. |

**Request access:** the page has no "Request access" button, and Idavoll sends no notification to the owner. The catalogue has a "Request access" kind of access method, but nothing in the web forms or the assistant tools creates it, and no code sends a message to an owner. To get access to something on another platform, ask the owner in person or by email. Their name is on the asset page.

### Usage counts

Only the owner sees a **Last 30 days** box with Views, Opens, Copies, Downloads and Read by an assistant. The numbers are totals per day. Idavoll never records who did it, so nobody can find out who used an asset. Your own actions on your own asset are not counted, and one person adds at most three counts a minute for one asset and kind. The counts show interest, not that the asset worked. See [spec 0013](../specifications/0013-usage-counters.md).

### Redact a secret

If a secret was saved, the owner can use **Redact a secret** in the side column. Enter the text in **Secret to remove**, add a **Reason** (optional), and choose **Redact**. Idavoll replaces every exact occurrence in the asset, including earlier revisions and history. This cannot be undone. It does not reach backups or copies people already downloaded, so revoke the secret at its provider too. PDF and zip files cannot be redacted. See [spec 0007](../specifications/0007-redaction.md).

## 8. Retire an asset

Retire an asset when nobody should use it any more.

1. Open the asset, choose **Edit**, and scroll to **Retire**.
2. Choose **Retire** and confirm "Retire this asset? Colleagues will no longer find it."

A retired asset disappears from Discover and colleagues can no longer open it. It stays in My Apps, marked **Retired**, with its history. You can no longer edit or share it. Retiring cannot be undone yet. If you only want to hide it, make it private instead (see [Share with teams](#5-share-with-teams)).

## 9. Personal access tokens

Your name in the header opens **Connect an assistant** at `/tokens`. A token lets an assistant such as Claude Code or Codex use Idavoll as you. It can see and change only what you can, and what it does is recorded under your name. For setup steps and what assistants can do, see [the assistant guide](mcp.md).

To create a token:

1. Enter a **Name**, for example "Claude Code on my laptop".
2. Tick the permissions:
   - **read**: search and read what you can see.
   - **write**: register and update your assets.
   - **manage**: ask to share or retire your assets. You confirm each request in Idavoll.
3. Choose **Expires after**: 30 days, 90 days or 1 year.
4. Choose **Create token**.

Idavoll shows the token once, with ready-made commands for Claude Code and Codex. Copy it, then choose **I have copied it**. It cannot be shown again. Treat it like a password.

Under **Your tokens** you can see each token's permissions, expiry and status (Active, Expired or Revoked). Choose **Revoke** to stop one at once.

When an assistant asks to share or retire your asset, a box titled "Your assistant is asking" appears on that asset page with **Confirm** and **Decline**. Nothing changes until you confirm, and requests expire after 24 hours.

**Connected apps** lists apps you signed in to with Idavoll, such as Claude Desktop. **Disconnect** stops them renewing access. An access token they already hold works for up to 15 minutes more.
