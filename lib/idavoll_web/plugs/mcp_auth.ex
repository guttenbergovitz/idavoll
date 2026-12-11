defmodule IdavollWeb.Plugs.McpAuth do
  @moduledoc """
  Authenticates MCP requests with a personal access token (ADR 0008) or an OAuth access token
  (ADR 0011).

  * `Authorization: Bearer idv_…` resolves to the token's user, who becomes the Ash actor.
    Token scopes go into the Ash context for `Idavoll.Mcp.Checks.TokenScope`.
  * Any other bearer is verified as a JWT from `Idavoll.Oauth2Server`. Its `sub` must be an
    active user; the granted scopes, the JWT id and the OAuth client id go into the context.
  * Anything else gets 401 with `WWW-Authenticate: Bearer realm="idavoll", resource_metadata="…"`
    pointing at the protected resource metadata, so OAuth clients can discover the server.
  * Requests are rate limited per token and, before authentication, per client address.
  """
  import Plug.Conn

  alias Idavoll.{Accounts, RateLimiter}

  def init(opts), do: opts

  def call(conn, _opts) do
    limits = Application.get_env(:idavoll, :mcp_rate_limits, per_token: 120, per_ip: 30)

    with :ok <- RateLimiter.hit({:mcp_ip, conn.remote_ip}, limits[:per_ip] * 4),
         {:ok, secret} <- bearer(conn),
         {:ok, user, token} <- authenticate(conn, secret, limits),
         :ok <- RateLimiter.hit({:mcp_token, token.id}, limits[:per_token]) do
      conn
      |> Ash.PlugHelpers.set_actor(user)
      |> Ash.PlugHelpers.set_context(%{
        token_scopes: token.scopes,
        # Pending actions link to personal access tokens only; an OAuth token is identified by its jti.
        token_id: if(token[:client_id], do: nil, else: token.id),
        oauth_jti: if(token[:client_id], do: token.id),
        oauth_client_id: token[:client_id],
        request_id: Logger.metadata()[:request_id]
      })
    else
      {:error, :rate_limited} -> deny(conn, 429, "rate_limited")
      _ -> deny(conn, 401, "invalid_token")
    end
  end

  # Failed attempts count against the client address, so guessing tokens is slow (T11).
  defp authenticate(conn, secret, limits) do
    with :ok <- RateLimiter.check({:mcp_failed, conn.remote_ip}, limits[:per_ip]) do
      case authenticate_secret(secret) do
        {:ok, _user, _token} = ok ->
          ok

        error ->
          RateLimiter.hit({:mcp_failed, conn.remote_ip}, limits[:per_ip])
          error
      end
    end
  end

  defp authenticate_secret("idv_" <> _ = secret), do: Accounts.authenticate_token(secret)
  defp authenticate_secret(jwt), do: Accounts.authenticate_access_token(jwt)

  defp bearer(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> secret] -> {:ok, String.trim(secret)}
      _ -> :error
    end
  end

  defp deny(conn, status, error) do
    conn
    |> put_resp_header("www-authenticate", challenge())
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(%{error: error}))
    |> halt()
  end

  defp challenge do
    metadata = IdavollWeb.Endpoint.url() <> "/.well-known/oauth-protected-resource/mcp"
    ~s(Bearer realm="idavoll", resource_metadata="#{metadata}")
  end
end
