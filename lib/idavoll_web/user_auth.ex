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
      conn |> redirect(to: ~p"/discover") |> halt()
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
    # Control characters (tab, newline and others) are rejected: browsers strip some of them, which
    # can turn "/\t/evil.example" into "//evil.example" (security review 0001, F9).
    if String.starts_with?(rest, ["/", "\\"]) or String.contains?(path, "\\") or
         path =~ ~r/[\x00-\x1f\x7f]/,
       do: ~p"/discover",
       else: path
  end

  # Find is home for signed-in people (spec 0015, section 4).
  def safe_return_to(_), do: ~p"/discover"

  defp renew_session(conn) do
    delete_csrf_token()

    conn
    |> configure_session(renew: true)
    |> clear_session()
  end

  defp maybe_store_return_to(%{method: "GET"} = conn),
    do: put_session(conn, :user_return_to, current_path(conn))

  defp maybe_store_return_to(conn), do: conn

  defp live_socket_id(user), do: Accounts.live_socket_id(user)

  defp signed_in?(%Scope{user: %Accounts.User{}}), do: true
  defp signed_in?(_), do: false

  defp request_id, do: Logger.metadata()[:request_id]

  ## LiveView

  def on_mount(:mount_current_scope, _params, session, socket),
    do: {:cont, mount_current_scope(socket, session)}

  def on_mount(:require_authenticated, _params, session, socket) do
    socket = mount_current_scope(socket, session)

    if signed_in?(socket.assigns.current_scope) do
      {:cont, watch_session(socket, session["user_token"])}
    else
      {:halt,
       socket
       |> Phoenix.LiveView.put_flash(:error, "Please sign in to continue.")
       |> Phoenix.LiveView.redirect(to: ~p"/sign-in")}
    end
  end

  # An open LiveView re-checks its session periodically, so an expired session or a disabled
  # user loses access without waiting for a reconnect (spec 0001, section 3).
  # ponytail: one query per open view per interval. Ceiling: thousands of open views.
  # Upgrade path: rely only on the disconnect broadcast plus a token expiry timer.
  defp watch_session(socket, token) do
    if Phoenix.LiveView.connected?(socket), do: schedule_session_check()
    attach_session_check(socket, token)
  end

  @doc """
  Attaches the periodic session check hook without scheduling a new timer. Hooks run in attach
  order, so a view whose own hooks must see `:check_session` first detaches and re-attaches it.
  """
  def attach_session_check(socket, token) do
    Phoenix.LiveView.attach_hook(socket, :session_check, :handle_info, fn
      :check_session, socket ->
        if Accounts.get_user_by_session_token(token) do
          schedule_session_check()
          {:halt, socket}
        else
          {:halt,
           socket
           |> Phoenix.LiveView.put_flash(:error, "Your session has ended. Please sign in again.")
           |> Phoenix.LiveView.redirect(to: ~p"/sign-in")}
        end

      _message, socket ->
        {:cont, socket}
    end)
  end

  defp schedule_session_check,
    do:
      Process.send_after(
        self(),
        :check_session,
        Application.get_env(:idavoll, :session_check_ms, 60_000)
      )

  defp mount_current_scope(socket, session) do
    Phoenix.Component.assign_new(socket, :current_scope, fn ->
      case session["user_token"] && Accounts.get_user_by_session_token(session["user_token"]) do
        %Accounts.User{} = user -> Scope.for_user(user, :web)
        _ -> Scope.anonymous()
      end
    end)
  end
end
