defmodule IdavollWeb.GovernanceGuard do
  @moduledoc """
  Re-checks governance rights on every event and message of an open LiveView.

  The scope is built once at mount, so a role removed or an account disabled afterwards would
  otherwise keep working until the socket closed. The hook reloads the user, hands the fresh
  one to the view as the actor, and on failure scrubs sensitive assigns and leaves the page.
  """
  use IdavollWeb, :verified_routes

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView

  alias Idavoll.Accounts
  alias Idavoll.Accounts.{Scope, User}
  alias IdavollWeb.UserAuth

  @sensitive [
    content: nil,
    previews: %{},
    history: [],
    accesses: [],
    redactions: [],
    active_access: nil
  ]

  def on_mount(:default, _params, session, socket) do
    # The session hook halts :check_session, so it is re-attached after the guard to let the
    # guard see that message first.
    {:cont,
     socket
     |> detach_hook(:session_check, :handle_info)
     |> attach_hook(:governance_guard_event, :handle_event, &guard/3)
     |> attach_hook(:governance_guard_info, :handle_info, &guard/2)
     |> UserAuth.attach_session_check(session["user_token"])}
  end

  defp guard(_event, _params, socket), do: check(socket)
  defp guard(_message, socket), do: check(socket)

  defp check(%{assigns: %{current_scope: %Scope{user: %User{id: id}} = scope}} = socket) do
    case Accounts.get_user(id) do
      %User{} = user ->
        if User.governance_admin?(user) and User.active?(user) do
          {:cont, assign(socket, :current_scope, %{scope | user: user})}
        else
          {:halt, revoke(socket)}
        end

      nil ->
        {:halt, revoke(socket)}
    end
  end

  defp revoke(socket) do
    socket
    |> scrub()
    |> put_flash(:error, "That page does not exist.")
    |> push_navigate(to: ~p"/")
  end

  defp scrub(socket) do
    socket =
      Enum.reduce(@sensitive, socket, fn {key, empty}, acc ->
        if Map.has_key?(acc.assigns, key), do: assign(acc, key, empty), else: acc
      end)

    if Map.has_key?(socket.assigns, :streams) and Map.has_key?(socket.assigns.streams, :assets),
      do: stream(socket, :assets, [], reset: true),
      else: socket
  end
end
