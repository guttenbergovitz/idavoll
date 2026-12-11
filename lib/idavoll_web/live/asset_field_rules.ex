defmodule IdavollWeb.AssetFieldRules do
  @moduledoc """
  Which detail fields the edit form shows for an asset type (spec 0011, section 5; bead
  idavoll-2be.28). The registration chooser fixes the same details for the same kinds. A field
  that is hidden is not submitted, so its stored value stays as it is. Nothing here changes
  the data model: type, source and environment stay independent (ADR 0005).
  """

  # Types whose environment follows from what they are: a skill, prompt or hosted assistant
  # runs on a chat platform, a script on someone's computer, a connector on a web service.
  @implied_environment ~w(skill prompt llm_artifact script mcp_server)
  # Types that are held by Idavoll and normally have no link of their own.
  @no_own_link ~w(skill prompt script)

  @doc "Whether to ask where it runs."
  def environment?(type), do: to_string(type) not in @implied_environment

  @doc """
  Whether to show the link field. An existing link, or a source that is a link, always shows,
  so a value that is stored is never hidden from its owner.
  """
  def link?(type, asset, params) do
    to_string(type) not in @no_own_link or asset.source_kind == :external_url or
      present?(asset.external_url) or present?(params["external_url"])
  end

  @doc "Whether to offer a snippet language. Prompts are plain text."
  def language?(type, asset),
    do: asset.source_kind == :inline_text and to_string(type) != "prompt"

  defp present?(value), do: is_binary(value) and String.trim(value) != ""
end
