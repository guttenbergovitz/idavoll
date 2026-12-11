defmodule IdavollWeb.Plugs.OAuthActor do
  @moduledoc """
  Gives the OAuth consent endpoints the signed-in person as the Ash actor, as the read-only
  `OAuthUser` view of the same row (ADR 0011). Runs after `require_authenticated_user`.
  """
  import Plug.Conn

  alias Idavoll.Accounts.OAuthUser

  def init(opts), do: opts

  def call(%{assigns: %{current_scope: %{user: %{id: id}}}} = conn, _opts) do
    case Ash.get(OAuthUser, id, authorize?: false) do
      {:ok, user} -> Ash.PlugHelpers.set_actor(conn, user)
      _ -> conn |> send_resp(403, "Forbidden") |> halt()
    end
  end

  def call(conn, _opts), do: conn |> send_resp(401, "Unauthorized") |> halt()
end
