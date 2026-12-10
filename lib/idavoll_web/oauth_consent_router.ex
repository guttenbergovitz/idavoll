defmodule IdavollWeb.OAuthConsentRouter do
  @moduledoc """
  The package's consent router behind two checks (ADR 0011): the redirect URI must equal a
  registered one exactly, and the page keeps the browser content security policy. Only
  `form-action` also allows the redirect origin, because the approval redirects there.
  """
  import Plug.Conn

  alias AshAuthentication.Phoenix.Oauth2Server.ConsentRouter
  alias Idavoll.Accounts.OAuthGuard

  def init(opts), do: ConsentRouter.init(opts)

  def call(conn, opts) do
    conn = Plug.Conn.fetch_query_params(conn)

    case redirect_for(conn) do
      {:ok, uri} ->
        csp = get_resp_header(conn, "content-security-policy")

        conn
        |> register_before_send(&allow_redirect_origin(&1, csp, uri))
        |> serialised(opts)

      :none ->
        serialised(conn, opts)

      :error ->
        conn |> send_resp(400, "The redirect URI is not registered for this client.") |> halt()
    end
  end

  # Consent and code issuance share the lock of disconnect and token requests, so a code is never
  # issued from a consent that is being withdrawn. The redirect is sent before the commit; the
  # client needs a browser round trip before it can present the code.
  defp serialised(conn, opts) do
    case Ash.PlugHelpers.get_actor(conn) do
      %{id: user_id} ->
        OAuthGuard.serialised(user_id, fn -> ConsentRouter.call(conn, opts) end)

      _ ->
        conn |> send_resp(401, "Unauthorized") |> halt()
    end
  end

  # The POST carries only a signed request, which was built from a checked GET.
  defp redirect_for(%{method: "GET", params: %{"client_id" => client_id} = params}),
    do: OAuthGuard.resolve_redirect_uri(client_id, params["redirect_uri"])

  defp redirect_for(%{method: "GET"}), do: :none
  defp redirect_for(_conn), do: :none

  defp allow_redirect_origin(conn, [csp], uri) do
    origin = uri |> URI.parse() |> Map.put(:path, nil) |> Map.put(:query, nil) |> URI.to_string()

    put_resp_header(
      conn,
      "content-security-policy",
      String.replace(csp, "form-action 'self'", "form-action 'self' #{origin}")
    )
  end

  defp allow_redirect_origin(conn, _csp, _uri), do: conn
end
