defmodule IdavollWeb.McpHelpers do
  @moduledoc "Calls the MCP endpoint the way a Streamable HTTP client does."
  import Plug.Conn
  import Phoenix.ConnTest

  @endpoint IdavollWeb.Endpoint

  def token(user, scopes) do
    {:ok, _token, secret} =
      Idavoll.Accounts.issue_token(Idavoll.Accounts.Scope.for_user(user), %{
        name: "test",
        scopes: scopes
      })

    secret
  end

  @doc "A signed OAuth access token for `user`, as the authorisation server would issue it."
  def oauth_token(user, scopes, opts \\ []) do
    {:ok, jwt, _claims} =
      AshAuthentication.Oauth2Server.Jwt.mint(
        Idavoll.Oauth2Server,
        [sub: user.id, client_id: Ecto.UUID.generate(), scope: Enum.join(scopes, " ")] ++ opts
      )

    jwt
  end

  def rpc(secret, method, params \\ %{}, remote_ip \\ unique_ip()) do
    %{build_conn() | remote_ip: remote_ip}
    |> put_req_header("authorization", "Bearer " <> secret)
    |> put_req_header("content-type", "application/json")
    |> put_req_header("accept", "application/json, text/event-stream")
    |> put_req_header("mcp-protocol-version", "2025-11-25")
    |> post("/mcp", Jason.encode!(%{jsonrpc: "2.0", id: 1, method: method, params: params}))
  end

  # Each request comes from its own address unless a test says otherwise, so rate-limit
  # counters from one test never leak into another.
  def unique_ip, do: {10, :rand.uniform(250), :rand.uniform(250), :rand.uniform(250)}

  @doc "Calls a tool; returns {:ok, decoded_result} or {:error, text}."
  def call_tool(secret, name, args \\ %{}) do
    conn = rpc(secret, "tools/call", %{name: name, arguments: %{input: args}})

    %{"result" => %{"content" => [%{"text" => text}], "isError" => error?}} =
      Jason.decode!(conn.resp_body)

    if error?, do: {:error, text}, else: {:ok, Jason.decode!(text)}
  end
end
