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
      "Use it where the owner says it runs. Check the notes and what you need first, below.",
      "Ask the owner if anything is unclear."
    ])
  end

  defp pick(%{source_kind: :stored_artifact}, _key, _name) do
    guide(:file, nil, nil, [
      "Choose Download. Idavoll gives you the file exactly as the owner uploaded it.",
      "Open it with a program you trust. Be careful with files that ask to run macros or scripts.",
      "Check the notes and what you need first, below. Ask the owner if anything is unclear."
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

  defp pick(%{source_kind: :external_url}, _key, name) do
    guide(:link, nil, nil, [
      "Choose Open. The thing lives on #{name}, so it opens in a new tab outside Idavoll.",
      "Sign in with your work account if you are asked.",
      "If you cannot get in, ask the owner shown on this page to give you access there. Idavoll cannot do that for you.",
      "Check the notes and what you need first, below."
    ])
  end

  defp pick(_asset, _key, _name) do
    guide(:describe, nil, nil, [
      "Read what it is for and the notes below.",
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
