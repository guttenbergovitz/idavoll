defmodule Idavoll.Catalogue.UseGuide do
  @moduledoc """
  The "How to use it" steps of an asset (spec 0011, section 5): one template per combination of
  type, source and platform, in plain language, with a generic fallback. Templates are data in
  this module. A template that was checked against the vendor's current help carries a
  `verified_on` date and a source, which the page and MCP show. All others say they are general
  guidance, because vendor screens change.

  The steps never contain text written by the owner. Only the platform name (set by governance
  admins) is filled in.

  ponytail: one function clause per combination, no template engine. Ceiling: about ten
  combinations. Upgrade path: one file per vendor once more exist.
  """

  alias Idavoll.Catalogue.Asset

  @type guide :: %{
          id: atom(),
          steps: [String.t()],
          verified_on: Date.t() | nil,
          source: String.t() | nil
        }

  # The day the vendor templates below were checked against the vendor's help pages.
  @checked ~D[2026-12-12]

  @general "General guidance, not checked against a vendor screen. Vendor menus change, so ask your IT team if a step does not match what you see."

  @doc "The guide for an asset whose platform is loaded."
  @spec build(Asset.t()) :: guide()
  def build(%Asset{} = asset), do: pick(asset, platform_key(asset), platform_name(asset))

  @doc "Shown with every guide that has no `verified_on`."
  def general_note, do: @general

  defp platform_key(%{platform: %{key: key}}), do: key
  defp platform_key(_asset), do: nil

  defp platform_name(%{platform: %{key: "other"}}), do: "the platform it was made on"
  defp platform_name(%{platform: %{name: name}}), do: name
  defp platform_name(_asset), do: "the platform it was made on"

  defp pick(%{asset_type: :skill, source_kind: :stored_artifact}, "claude", _name) do
    guide(:claude_skill, ~D[2026-12-11], "Claude Help Center, \"Use skills in Claude\"", [
      "Choose Download and keep the .zip file as it is. Do not unzip it.",
      "Open Claude and go to Customize, then Skills.",
      "Click the + button, then + Create skill, then Upload a skill, and choose the .zip file.",
      "Switch the skill on. Test it with a request the skill is meant for.",
      "If you cannot upload skills, your organisation may have switched that off. Ask your Claude administrator."
    ])
  end

  defp pick(%{asset_type: :skill, source_kind: :stored_artifact}, _key, name) do
    guide(:skill_file, nil, nil, [
      "Choose Download and keep the .zip file.",
      "Open the skills or custom instructions settings of #{name} or of your AI assistant.",
      "Upload the .zip file if it accepts skills. If it does not, unzip it and follow the instructions in SKILL.md.",
      "Test it with a request the skill is meant for."
    ])
  end

  defp pick(%{asset_type: :prompt, source_kind: :inline_text}, _key, name) do
    guide(:prompt, nil, nil, [
      "Choose Copy.",
      "Open #{name} or your AI assistant and start a new conversation.",
      "Paste the prompt. Replace anything in square brackets with your own details.",
      "Do not paste passwords or personal data into it."
    ])
  end

  defp pick(%{source_kind: :inline_text}, _key, _name) do
    guide(:text, nil, nil, [
      "Read the text first. Idavoll only stores it and never runs it.",
      "Choose Copy, or Download to keep it as a file.",
      "Use it where the owner says it runs. Check what you need first and the owner's notes on this page.",
      "Ask the owner if anything is unclear."
    ])
  end

  defp pick(%{source_kind: :stored_artifact}, "n8n", _name) do
    guide(:n8n_file, @checked, "n8n Docs, \"Export and import\"", [
      "Choose Download to get the workflow file (.json).",
      "Open n8n and create a new workflow.",
      "Use Import from File in the workflow menu and choose the file. You can also paste the JSON onto the canvas.",
      "Connect your own accounts in every step that needs credentials. The file does not carry the owner's credentials.",
      "Test the workflow before you switch it on."
    ])
  end

  defp pick(%{source_kind: :stored_artifact}, _key, _name) do
    guide(:file, nil, nil, [
      "Choose Download. Idavoll gives you the file exactly as the owner uploaded it.",
      "Open it with a program you trust. Be careful with files that ask to run macros or scripts.",
      "Check what you need first and the owner's notes on this page. Ask the owner if anything is unclear."
    ])
  end

  defp pick(%{asset_type: :mcp_server} = asset, _key, _name) do
    guide(:connector, nil, nil, [
      "Read what data it can reach, under Connector on this page. Only connect it if that is acceptable for your work.",
      "Copy the connector address from the same panel.",
      "Add it in the connectors or tools settings of your AI assistant.",
      sign_in_step(asset.auth_method),
      "Organisations often control which connectors are allowed, so ask your IT team before connecting."
    ])
  end

  # Links to something hosted on a vendor platform. Checked against each vendor's help on
  # 2026-12-12 (bead idavoll-9q6). Vendor screens change; the date is shown with the steps.
  defp pick(%{source_kind: :external_url}, "chatgpt", _name) do
    guide(:chatgpt_link, @checked, "OpenAI Help Center, \"Sharing and publishing GPTs\"", [
      "Choose Open and sign in to ChatGPT with your work account.",
      "Custom GPTs are being retired: on most plans they stopped working on 11 December 2026. If the link opens a GPT that is no longer available, ask the owner what replaced it, for example a project or a plugin.",
      "If ChatGPT says you have no access, ask the owner to share it with you or with your group in the workspace.",
      "Sharing between workspaces depends on your organisation's settings. Ask your ChatGPT administrator if it stays blocked."
    ])
  end

  defp pick(%{source_kind: :external_url}, "gemini", _name) do
    guide(:gemini_link, @checked, "Google Gemini Help, \"Share a Gem from Gemini Apps\"", [
      "Choose Open. Gems open in the Gemini web app, signed in with your work account.",
      "If you have no access, ask the owner to share the Gem with your email address. Owners share from the Gemini web app, next to the Gem.",
      "Shared Gems follow your organisation's Google Drive sharing rules. If sharing is switched off, ask your Google Workspace administrator.",
      "Google is moving from Gems to skills, so the owner may send you a skill instead."
    ])
  end

  defp pick(%{source_kind: :external_url}, "microsoft-copilot", _name) do
    guide(:copilot_link, @checked, "Microsoft Support, \"How to share your agent\"", [
      "Choose Open. The agent opens in the Microsoft 365 Copilot app, signed in with your work account.",
      "You need a Microsoft 365 Copilot licence to use most agents. Ask your IT team if you do not have one.",
      "If you cannot open it, ask the owner to share the agent with you: in Copilot, More, then Share, then Specific users in your organisation.",
      "If the agent answers from SharePoint files, you also need access to those files."
    ])
  end

  defp pick(%{source_kind: :external_url}, "bolt", _name) do
    guide(
      :bolt_link,
      @checked,
      "Bolt Help Center, \"Share and collaborate on your Bolt project\"",
      [
        "Choose Open. A published Bolt site opens in your browser.",
        "If the site asks you to sign in or is private, ask the owner to invite you from the Publish menu.",
        "To change it rather than use it, ask the owner to share the project with you from the Share menu, with view, edit or owner access.",
        "An invite link expires. If it has, choose Request access on that page."
      ]
    )
  end

  defp pick(%{source_kind: :external_url}, "lovable", _name) do
    guide(
      :lovable_link,
      @checked,
      "Lovable Docs, \"Share a project\" and \"Control who can visit your published app\"",
      [
        "Choose Open. A published Lovable app opens in your browser.",
        "If it asks you to sign in, the owner has limited who can visit it. Ask them to add you.",
        "To change it rather than use it, ask the owner to invite you to the project from its Share menu.",
        "Some workspaces only let admins invite people. Ask the owner if the invite does not arrive."
      ]
    )
  end

  defp pick(%{source_kind: :external_url}, "replit", _name) do
    guide(
      :replit_link,
      @checked,
      "Replit Docs, \"Publish your app\" and \"Who can access your app\"",
      [
        "Choose Open. A published Replit app opens in your browser.",
        "If it asks you to sign in, the owner has limited it, for example to members of their workspace. Sign in with the account they invited, or ask them to add you.",
        "A preview link from the editor is not meant for sharing and does not give access. Ask the owner for the published link.",
        "To change it rather than use it, ask the owner to invite you from Invite in the project."
      ]
    )
  end

  defp pick(%{source_kind: :external_url}, "zapier", _name) do
    guide(:zapier_link, @checked, "Zapier Help Center, \"Share a template of your Zap\"", [
      "Choose Open and sign in to Zapier. A shared Zap link gives you your own copy.",
      "The copy does not include the owner's connected accounts or data. Connect your own accounts in each step.",
      "Check every step, then switch the Zap on. It runs in your account and uses your tasks.",
      "Your organisation may control which apps can be connected. Ask your IT team if one is blocked."
    ])
  end

  defp pick(%{source_kind: :external_url}, "make", _name) do
    guide(:make_link, @checked, "Make Help Center, \"Scenario sharing\"", [
      "Choose Open. The public scenario page shows what the scenario does.",
      "Sign in to Make and create a copy of the scenario in your own account.",
      "Connect your own accounts in each module. The copy does not use the owner's connections.",
      "Run it once to test, then schedule it."
    ])
  end

  defp pick(%{source_kind: :external_url}, "n8n", _name) do
    guide(:n8n_link, @checked, "n8n Docs, \"Share with others\"", [
      "Choose Open and sign in to your organisation's n8n.",
      "Workflows are shared through projects. If you cannot see it, ask the owner to add you to the project that holds it.",
      "To run your own version, ask the owner for the workflow file and import it with Import from File.",
      "Use your own credentials where a step needs them."
    ])
  end

  defp pick(%{source_kind: :external_url}, _key, name) do
    guide(:link, nil, nil, [
      "Choose Open. The thing lives on #{name}, so it opens in a new tab outside Idavoll.",
      "Sign in with your work account if you are asked.",
      "If you cannot get in, ask the owner shown on this page to give you access there. Idavoll cannot do that for you.",
      "Check what you need first and the owner's notes on this page."
    ])
  end

  defp pick(_asset, _key, _name) do
    guide(:describe, nil, nil, [
      "Read what it does and the owner's notes on this page.",
      "Ask the owner shown on this page how to get access to it."
    ])
  end

  defp sign_in_step(:none), do: "It asks for no sign-in."

  defp sign_in_step(:oauth),
    do: "Sign in with your organisation account when you are asked."

  defp sign_in_step(:token),
    do: "Ask the owner for a token. Keep it secret and never paste it into a chat or a document."

  defp sign_in_step(_other), do: "Ask the owner shown on this page how to sign in."

  defp guide(id, verified_on, source, steps),
    do: %{id: id, steps: steps, verified_on: verified_on, source: source}
end
