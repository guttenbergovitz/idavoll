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

  def from(:revision_required),
    do:
      forbidden(
        "pass the revision number from the first response when you continue with next_offset, so a new upload cannot change the text you are reading"
      )

  def from(:idempotency_key_reused),
    do: forbidden("this idempotency key was already used for a different registration")

  def from(%Ash.Error.Invalid{errors: errors} = error) do
    case Enum.find(errors, &match?(%Idavoll.Catalogue.Errors.SecretRisk{}, &1)) do
      %{hits: hits} ->
        forbidden(
          "this looks like it contains a secret (#{Idavoll.Catalogue.Errors.SecretRisk.describe(hits)}). " <>
            "Nothing was saved. Ask the user whether to save anyway; removing the secret from the text is safer, " <>
            "and a leaked key should be revoked at its provider. If the user agrees, retry with confirm_secret_risk: true."
        )

      nil ->
        {:error, error}
    end
  end

  def from(%{__exception__: true} = error), do: {:error, error}
  def from(_other), do: forbidden("the request could not be completed")
end

defimpl AshAi.ToToolError, for: Idavoll.Mcp.ToolError do
  def to_tool_error(error), do: error.text
end
