defmodule IdavollWeb.UserAuth do
  @moduledoc """
  Session handling and route protection. Puts an `Idavoll.Accounts.Scope` in
  `@current_scope` on every browser request and LiveView mount.

  The user and token state are re-read on every request and mount, so a disabled user or an
  expired session stops working immediately (threat model T6).
  """
  use IdavollWeb, :verified_routes

  import Plug.Conn
  import Phoenix.Controller

  alias Idavoll.Accounts
  alias Idavoll.Accounts.Scope

  @session_key :user_token

  ## Plugs

  def fetch_current_scope(conn, _opts) do
    token = get_session(conn, @session_key)

    case token && Accounts.get_user_by_session_token(token) do
      %Accounts.User{} = user ->
        assign(conn, :current_scope, Scope.for_user(user, :web, request_id()))

      _ ->
        conn = if token, do: delete_session(conn, @session_key), else: conn
        assign(conn, :current_scope, Scope.anonymous())
    end
  end

  def require_authenticated_user(conn, _opts) do
    if signed_in?(conn.assigns[:current_scope]) do
      conn
    else
      conn
      |> maybe_store_return_to()
      |> put_flash(:error, "Please sign in to continue.")
      |> redirect(to: ~p"/sign-in")
      |> halt()
    end
  end

  def redirect_if_signed_in(conn, _opts) do
    if signed_in?(conn.assigns[:current_scope]) do
      conn |> redirect(to: ~p"/teams") |> halt()
    else
      conn
    end
  end

  ## Sign in and out

  @doc "Starts a fresh session for `user` and redirects to the stored return path."
  def log_in_user(conn, user) do
    token = Accounts.create_session_token(user)
    return_to = get_session(conn, :user_return_to)

    conn
    |> renew_session()
    |> put_session(@session_key, token)
    |> put_session(:live_socket_id, live_socket_id(user))
    |> redirect(to: safe_return_to(return_to))
  end

  def log_out_user(conn) do
    Accounts.delete_session_token(get_session(conn, @session_key))

    if live_socket_id = get_session(conn, :live_socket_id) do
      IdavollWeb.Endpoint.broadcast(live_socket_id, "disconnect", %{})
    end

    conn
    |> renew_session()
    |> redirect(to: ~p"/")
  end

  @doc "Disconnects every LiveView of `user`, for example after disabling them."
  def disconnect_user(user),
    do: IdavollWeb.Endpoint.broadcast(live_socket_id(user), "disconnect", %{})

  @doc """
  Only same-site relative paths are accepted as return targets, so a crafted link cannot
  send a freshly signed-in user to another site (threat model T7).
  """
  def safe_return_to("/" <> rest = path) do
    if String.starts_with?(rest, ["/", "\\"]) or String.contains?(path, ["\\", "\n", "\r"]),
      do: ~p"/teams",
      else: path
  end

  def safe_return_to(_), do: ~p"/teams"

  defp renew_session(conn) do
    delete_csrf_token()

    conn
    |> configure_session(renew: true)
    |> clear_session()
  end

  defp maybe_store_return_to(%{method: "GET"} = conn),
    do: put_session(conn, :user_return_to, current_path(conn))

  defp maybe_store_return_to(conn), do: conn

  defp live_socket_id(user), do: "user_sessions:#{user.id}"

  defp signed_in?(%Scope{user: %Accounts.User{}}), do: true
  defp signed_in?(_), do: false

  defp request_id, do: Logger.metadata()[:request_id]

  ## LiveView

  def on_mount(:mount_current_scope, _params, session, socket),
    do: {:cont, mount_current_scope(socket, session)}

  def on_mount(:require_authenticated, _params, session, socket) do
    socket = mount_current_scope(socket, session)

    if signed_in?(socket.assigns.current_scope) do
      {:cont, socket}
    else
      {:halt,
       socket
       |> Phoenix.LiveView.put_flash(:error, "Please sign in to continue.")
       |> Phoenix.LiveView.redirect(to: ~p"/sign-in")}
    end
  end

  defp mount_current_scope(socket, session) do
    Phoenix.Component.assign_new(socket, :current_scope, fn ->
      case session["user_token"] && Accounts.get_user_by_session_token(session["user_token"]) do
        %Accounts.User{} = user -> Scope.for_user(user, :web)
        _ -> Scope.anonymous()
      end
    end)
  end
end
