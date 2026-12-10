defmodule IdavollWeb.OAuthProtocol do
  @moduledoc """
  The package's protocol router behind the checks it does not make (ADR 0011, spec 0008):

  * `/register` and `/token` are rate limited per address (`:oauth_rate_limits`);
  * registered redirect URIs must be plain https or loopback URLs;
  * a token request or revocation runs in a transaction that holds a lock for the person, so a
    disconnect, a code exchange, a refresh rotation and a revocation never interleave; the
    response is sent after the commit; a code is refused when the current consent does not cover
    its scope;
  * a refresh token is only handed out for a grant that includes `offline_access`.
  """
  import Plug.Conn

  alias AshAuthentication.Phoenix.Oauth2Server.{Errors, ProtocolRouter}
  alias AshAuthentication.Oauth2Server.Token
  alias Idavoll.Accounts.OAuthGuard
  alias Idavoll.RateLimiter

  @server Idavoll.Oauth2Server
  @default_limits [register: 20, token: 120]

  def init(opts), do: ProtocolRouter.init(opts)

  def call(%{method: "POST", path_info: ["register"]} = conn, opts) do
    with :ok <- rate_limit(conn, :register),
         :ok <- check_redirect_uris(conn) do
      ProtocolRouter.call(conn, opts)
    else
      {:error, :rate_limited} -> too_many(conn)
      {:error, :redirect} -> invalid_redirect(conn)
    end
  end

  def call(%{method: "POST", path_info: ["token"]} = conn, opts) do
    case rate_limit(conn, :token) do
      :ok -> token(conn, opts)
      {:error, :rate_limited} -> too_many(conn)
    end
  end

  def call(%{method: "POST", path_info: ["revoke"]} = conn, opts), do: revoke(conn, opts)

  def call(conn, opts), do: ProtocolRouter.call(conn, opts)

  defp token(conn, opts) do
    params = conn.params || %{}

    case OAuthGuard.owner(params) do
      {:ok, user_id, client_id} ->
        result =
          OAuthGuard.serialised(user_id, fn -> exchange(params, user_id, client_id, conn) end)

        respond_token(conn, result)

      :error ->
        ProtocolRouter.call(conn, opts)
    end
  end

  # Revoking takes the same lock, so a rotation cannot leave a usable successor behind.
  defp revoke(conn, opts) do
    params = conn.params || %{}

    case OAuthGuard.refresh_owner(params["token"]) do
      {:ok, user_id, _client_id} ->
        result =
          OAuthGuard.serialised(user_id, fn ->
            Token.revoke(@server, params, request_opts(conn))
          end)

        respond_revoke(conn, result)

      :error ->
        ProtocolRouter.call(conn, opts)
    end
  end

  # The token work happens inside the transaction; the response is built and sent after it
  # committed, so no token reaches a client that the database does not know about.
  defp exchange(%{"grant_type" => "authorization_code"} = params, user_id, client_id, conn) do
    scope = OAuthGuard.code_scope(params["code"]) || ""

    if OAuthGuard.consent_covers?(user_id, client_id, scope) do
      @server
      |> Token.exchange_authorization_code(params, request_opts(conn))
      |> without_unrequested_refresh(scope)
    else
      OAuthGuard.drop_code(params["code"])
      {:error, :invalid_code}
    end
  end

  defp exchange(%{"grant_type" => "refresh_token"} = params, _user_id, _client_id, conn),
    do: Token.exchange_refresh_token(@server, params, request_opts(conn))

  defp exchange(_params, _user_id, _client_id, _conn), do: {:error, :unsupported_grant_type}

  # The package starts a refresh chain for every client that registered the grant type.
  defp without_unrequested_refresh({:ok, %{refresh_token: raw} = response}, scope)
       when is_binary(raw) do
    if "offline_access" in String.split(scope, " ") do
      {:ok, response}
    else
      OAuthGuard.revoke_refresh_family(raw)
      {:ok, Map.put(response, :refresh_token, nil)}
    end
  end

  defp without_unrequested_refresh(result, _scope), do: result

  defp respond_token(conn, {:ok, response}) do
    json =
      %{
        "access_token" => response.access_token,
        "token_type" => response.token_type,
        "expires_in" => response.expires_in,
        "scope" => response.scope
      }
      |> then(
        &if(response.refresh_token,
          do: Map.put(&1, "refresh_token", response.refresh_token),
          else: &1
        )
      )

    conn
    |> put_resp_header("content-type", "application/json")
    |> put_resp_header("cache-control", "no-store")
    |> send_resp(200, Jason.encode!(json))
    |> halt()
  end

  defp respond_token(conn, {:error, reason}), do: send_error(conn, reason)

  defp respond_revoke(conn, :ok) do
    conn |> put_resp_header("cache-control", "no-store") |> send_resp(200, "") |> halt()
  end

  defp respond_revoke(conn, {:error, :unsupported_token_type}) do
    Errors.send_oauth_error(
      conn,
      400,
      "unsupported_token_type",
      "access tokens cannot be revoked"
    )
  end

  defp respond_revoke(conn, {:error, :server_error}) do
    conn |> put_resp_header("cache-control", "no-store") |> send_resp(503, "") |> halt()
  end

  defp respond_revoke(conn, {:error, reason}), do: send_error(conn, reason)

  defp send_error(conn, :unsupported_grant_type),
    do: Errors.send_oauth_error(conn, 400, "unsupported_grant_type", nil)

  defp send_error(conn, reason) do
    case {Errors.describe_token_error(reason), authorization_scheme(conn)} do
      {{_status, "invalid_client" = code, desc}, "basic"} ->
        conn
        |> put_resp_header("www-authenticate", ~s|Basic realm="#{@server.issuer_url(%{})}"|)
        |> Errors.send_oauth_error(401, code, desc)

      {{status, code, desc}, _scheme} ->
        Errors.send_oauth_error(conn, status, code, desc)
    end
  end

  defp request_opts(conn), do: [authorization_scheme: authorization_scheme(conn)]

  defp authorization_scheme(conn) do
    case get_req_header(conn, "authorization") do
      [header | _] -> header |> String.split(" ", parts: 2) |> hd() |> String.downcase()
      [] -> nil
    end
  end

  defp check_redirect_uris(%{body_params: %{"redirect_uris" => uris}}) when is_list(uris) do
    if Enum.all?(uris, &OAuthGuard.valid_redirect_uri?/1), do: :ok, else: {:error, :redirect}
  end

  defp check_redirect_uris(_conn), do: :ok

  defp rate_limit(conn, kind) do
    limits = Application.get_env(:idavoll, :oauth_rate_limits, @default_limits)
    RateLimiter.hit({:"oauth_#{kind}", conn.remote_ip}, limits[kind])
  end

  defp too_many(conn) do
    conn
    |> put_resp_header("retry-after", "60")
    |> Errors.send_oauth_error(429, "temporarily_unavailable", "too many requests")
  end

  defp invalid_redirect(conn),
    do: Errors.send_dcr_error(conn, "invalid_redirect_uri", "redirect URI is not acceptable")
end
