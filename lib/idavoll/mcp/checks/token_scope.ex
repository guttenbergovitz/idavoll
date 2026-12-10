defmodule Idavoll.Mcp.Checks.TokenScope do
  @moduledoc """
  Passes when the request's access token carries `scope` (threat model T18, test S16).
  The MCP plug puts the token scopes in the Ash context; without them the check fails closed.
  """
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(opts), do: "access token has the #{opts[:scope]} scope"

  @impl true
  def match?(_actor, %{subject: %{context: context}}, opts) do
    opts[:scope] in Map.get(context || %{}, :token_scopes, [])
  end

  def match?(_actor, _context, _opts), do: false
end
