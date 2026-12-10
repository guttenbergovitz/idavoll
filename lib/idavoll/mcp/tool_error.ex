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

  def from(:idempotency_key_reused),
    do: forbidden("this idempotency key was already used for a different registration")

  def from(%{__exception__: true} = error), do: {:error, error}
  def from(_other), do: forbidden("the request could not be completed")
end

defimpl AshAi.ToToolError, for: Idavoll.Mcp.ToolError do
  def to_tool_error(error), do: error.text
end
