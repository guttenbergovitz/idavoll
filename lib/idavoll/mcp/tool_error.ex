defmodule Idavoll.Mcp.ToolError do
  @moduledoc """
  An error whose message is safe to show the MCP client. Unknown errors stay generic
  ("unexpected error occurred"), so internal details never reach the assistant.
  """
  use Splode.Error, fields: [:text], class: :forbidden

  def message(%{text: text}), do: text

  def forbidden(text), do: {:error, exception(text: text)}

  @doc "Maps facade errors to client-safe ones; Ash errors pass through to ash_ai's own rendering."
  def from(:not_found), do: forbidden("not found, or not shared with you")

  def from(:binary_artifact),
    do:
      forbidden(
        "this file is a PDF or zip archive and is not available over MCP; get_asset lists its name, size and SHA-256, and the owner can download it in a browser"
      )

  def from(:revision_changed),
    do:
      forbidden(
        "the asset was updated while you were reading it, so that revision is no longer available to you. Start again from offset 0 without a revision to read the current text"
      )

  def from(:revision_required),
    do:
      forbidden(
        "pass the revision number from the first response when you continue with next_offset, so a new upload cannot change the text you are reading"
      )

  def from(:idempotency_key_reused),
    do: forbidden("this idempotency key was already used for a different registration")

  def from(%Ash.Error.Invalid{errors: errors} = error) do
    messages =
      Enum.flat_map(errors, fn
        %Idavoll.Catalogue.Errors.SecretRisk{hits: hits} -> [secret_message(hits)]
        %Idavoll.Catalogue.Errors.PlatformRisk{} = risk -> [platform_message(risk)]
        %Idavoll.Catalogue.Errors.PlatformBlocked{} = blocked -> [blocked_message(blocked)]
        _other -> []
      end)

    case messages do
      [] -> {:error, error}
      messages -> forbidden(Enum.join(messages, " "))
    end
  end

  def from(%{__exception__: true} = error), do: {:error, error}
  def from(_other), do: forbidden("the request could not be completed")

  defp secret_message(hits) do
    "this looks like it contains a secret (#{Idavoll.Catalogue.Errors.SecretRisk.describe(hits)}). " <>
      "Nothing was saved. Ask the user whether to save anyway; removing the secret from the text is safer, " <>
      "and a leaked key should be revoked at its provider. If the user agrees, retry with confirm_secret_risk: true."
  end

  # Admin-written platform names are untrusted: instructions refer to the slug key only.
  defp platform_message(%{platform_key: key}) do
    "platform #{key} is prohibited, so governance will be told about this asset. " <>
      "Nothing was saved. Ask the user whether to save anyway or to pick another platform. " <>
      "If the user agrees, retry with confirm_platform_risk: true."
  end

  defp blocked_message(%{platform_key: key}) do
    "registering on platform #{key} is blocked by the governance team. Nothing was saved. " <>
      "Choose another platform or ask governance."
  end
end

defimpl AshAi.ToToolError, for: Idavoll.Mcp.ToolError do
  def to_tool_error(error), do: error.text
end
