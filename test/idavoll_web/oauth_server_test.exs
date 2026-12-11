defmodule IdavollWeb.OAuthServerTest do
  use IdavollWeb.ConnCase, async: true

  import Idavoll.AccountsFixtures

  @redirect "http://127.0.0.1:53682/callback"

  defp register(conn, attrs \\ %{}) do
    body =
      Map.merge(
        %{
          "client_name" => "Claude Desktop",
          "redirect_uris" => [@redirect],
          "grant_types" => ["authorization_code", "refresh_token"],
          "response_types" => ["code"],
          "token_endpoint_auth_method" => "none"
        },
        attrs
      )

    conn |> put_req_header("content-type", "application/json") |> post("/oauth/register", body)
  end

  defp pkce do
    verifier = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    {verifier, Base.url_encode64(:crypto.hash(:sha256, verifier), padding: false)}
  end

  defp authorize_params(client_id, challenge, extra \\ %{}) do
    Map.merge(
      %{
        "response_type" => "code",
        "client_id" => client_id,
        "redirect_uri" => @redirect,
        "code_challenge" => challenge,
        "code_challenge_method" => "S256",
        "scope" => "read offline_access",
        "resource" => Idavoll.Oauth2Server.resource_url(),
        "state" => "xyz"
      },
      extra
    )
  end

  defp consent_request(conn) do
    [_, value] = Regex.run(~r/name="consent_request" value="([^"]+)"/, html_response(conn, 200))
    value |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string() |> unescape()
  end

  defp unescape(value),
    do: value |> String.replace("&amp;", "&") |> String.replace("&#39;", "'")

  # Registers a client, signs `user` in, approves and returns {client_id, verifier, code}.
  defp approved_code(user, params \\ %{}, client_attrs \\ %{}) do
    client_id =
      register(build_conn(), client_attrs) |> json_response(201) |> Map.fetch!("client_id")

    {verifier, challenge} = pkce()
    query = authorize_params(client_id, challenge, params)
    conn = build_conn() |> log_in_user(user)
    page = get(conn, "/oauth/authorize", query)

    approved =
      post(conn, "/oauth/authorize", %{
        "consent_request" => consent_request(page),
        "action" => "approve"
      })

    location = redirected_to(approved, 302)
    assert String.starts_with?(location, @redirect)

    %{"code" => code, "state" => "xyz"} =
      location |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()

    {client_id, verifier, code}
  end

  defp token(params), do: post(build_conn(), "/oauth/token", params)

  defp exchange(client_id, verifier, code, extra \\ %{}) do
    token(
      Map.merge(
        %{
          "grant_type" => "authorization_code",
          "client_id" => client_id,
          "code" => code,
          "code_verifier" => verifier,
          "redirect_uri" => @redirect,
          "resource" => Idavoll.Oauth2Server.resource_url()
        },
        extra
      )
    )
  end

  describe "metadata" do
    test "authorisation server metadata matches the issuer" do
      meta = build_conn() |> get("/.well-known/oauth-authorization-server") |> json_response(200)
      issuer = IdavollWeb.Endpoint.url()
      assert meta["issuer"] == issuer
      assert meta["authorization_endpoint"] == issuer <> "/oauth/authorize"
      assert meta["token_endpoint"] == issuer <> "/oauth/token"
      assert meta["registration_endpoint"] == issuer <> "/oauth/register"
      assert meta["code_challenge_methods_supported"] == ["S256"]
      assert "authorization_code" in meta["grant_types_supported"]
      assert "refresh_token" in meta["grant_types_supported"]
      assert "offline_access" in meta["scopes_supported"]
    end

    test "openid-configuration is served" do
      assert build_conn() |> get("/.well-known/openid-configuration") |> json_response(200)
    end

    test "protected resource metadata names the server and scopes, also path-suffixed" do
      for path <- [
            "/.well-known/oauth-protected-resource",
            "/.well-known/oauth-protected-resource/mcp"
          ] do
        meta = build_conn() |> get(path) |> json_response(200)
        assert meta["resource"] == Idavoll.Oauth2Server.resource_url()
        assert IdavollWeb.Endpoint.url() in meta["authorization_servers"]
        assert Enum.all?(["read", "write", "manage"], &(&1 in meta["scopes_supported"]))
      end
    end
  end

  describe "registration" do
    test "registers a public client with a loopback http redirect" do
      body = register(build_conn()) |> json_response(201)
      assert body["client_id"]
      refute body["client_secret"]
    end

    test "accepts an https redirect" do
      assert register(build_conn(), %{
               "redirect_uris" => ["https://claude.ai/api/mcp/auth_callback"]
             }).status == 201
    end

    test "rejects redirect URIs that browsers and parsers read differently" do
      for uri <- [
            "http://evil.example\\@127.0.0.1/callback",
            "https://user:pass@example.com/cb",
            "https://example.com/cb\r\nx",
            "https://example.com/c b",
            "https://example.com/cb#"
          ] do
        assert register(build_conn(), %{"redirect_uris" => [uri]}).status == 400,
               "expected #{inspect(uri)} to be rejected"
      end
    end

    test "rejects http on a non-loopback host, fragments and bad schemes" do
      for uri <- ["http://example.com/cb", "https://example.com/cb#frag", "javascript:alert(1)"] do
        assert register(build_conn(), %{"redirect_uris" => [uri]}).status == 400,
               "expected #{uri} to be rejected"
      end
    end
  end

  describe "authorisation" do
    setup do
      %{user: user_fixture()}
    end

    test "an anonymous visitor goes to sign-in and returns to the same request", %{user: user} do
      client_id = register(build_conn()) |> json_response(201) |> Map.fetch!("client_id")
      {_verifier, challenge} = pkce()
      query = authorize_params(client_id, challenge)

      conn = get(build_conn(), "/oauth/authorize", query)
      assert redirected_to(conn) == "/sign-in"

      return = Plug.Conn.get_session(conn, :user_return_to)

      assert return == "/oauth/authorize?" <> URI.encode_query(query) or
               String.starts_with?(return, "/oauth/authorize?")

      signed_in = post(recycle(conn), "/dev/sign-in", %{"email" => user.email})
      assert redirected_to(signed_in) == return
    end

    test "the consent screen names the client, host and scopes and escapes the name", %{
      user: user
    } do
      client_id =
        register(build_conn(), %{"client_name" => "<script>alert(1)</script>"})
        |> json_response(201)
        |> Map.fetch!("client_id")

      {_verifier, challenge} = pkce()

      conn =
        build_conn()
        |> log_in_user(user)
        |> get("/oauth/authorize", authorize_params(client_id, challenge))

      html = html_response(conn, 200)

      assert html =~ "&lt;script&gt;alert(1)&lt;/script&gt;"
      refute html =~ "<script>alert(1)"
      assert html =~ "127.0.0.1"
      assert html =~ "offline_access"
      assert html =~ "oauth-approve"
      assert html =~ "oauth-deny"
    end

    test "the redirect URI must equal a registered one, port included", %{user: user} do
      client_id = register(build_conn()) |> json_response(201) |> Map.fetch!("client_id")
      {_verifier, challenge} = pkce()
      conn = build_conn() |> log_in_user(user)

      for uri <- ["http://127.0.0.1:9999/callback", "http://evil.example\\@127.0.0.1/callback"] do
        response =
          get(
            conn,
            "/oauth/authorize",
            authorize_params(client_id, challenge, %{"redirect_uri" => uri})
          )

        assert response.status == 400, "expected #{uri} to be refused"
        assert get_resp_header(response, "location") == []
      end
    end

    test "the consent page keeps the browser policy and allows only the redirect origin", %{
      user: user
    } do
      client_id = register(build_conn()) |> json_response(201) |> Map.fetch!("client_id")
      {_verifier, challenge} = pkce()

      conn =
        build_conn()
        |> log_in_user(user)
        |> get("/oauth/authorize", authorize_params(client_id, challenge))

      [csp] = get_resp_header(conn, "content-security-policy")
      assert csp =~ "default-src 'self'"
      assert csp =~ "script-src 'self'"
      assert csp =~ "frame-ancestors 'none'"
      assert csp =~ "form-action 'self' http://127.0.0.1:53682;"
    end

    test "deny redirects with access_denied", %{user: user} do
      client_id = register(build_conn()) |> json_response(201) |> Map.fetch!("client_id")
      {_verifier, challenge} = pkce()
      conn = build_conn() |> log_in_user(user)
      page = get(conn, "/oauth/authorize", authorize_params(client_id, challenge))

      denied =
        post(conn, "/oauth/authorize", %{
          "consent_request" => consent_request(page),
          "action" => "deny"
        })

      assert redirected_to(denied, 302) =~ "error=access_denied"
    end

    test "PKCE is required and plain is refused", %{user: user} do
      client_id = register(build_conn()) |> json_response(201) |> Map.fetch!("client_id")
      {_verifier, challenge} = pkce()
      conn = build_conn() |> log_in_user(user)

      missing =
        authorize_params(client_id, challenge)
        |> Map.drop(["code_challenge", "code_challenge_method"])

      plain = authorize_params(client_id, challenge, %{"code_challenge_method" => "plain"})

      for query <- [missing, plain] do
        res = get(conn, "/oauth/authorize", query)
        assert res.status in [302, 400]
        refute res.status == 200
      end
    end

    test "a redirect URI that was not registered is refused without redirecting", %{user: user} do
      client_id = register(build_conn()) |> json_response(201) |> Map.fetch!("client_id")
      {_verifier, challenge} = pkce()

      query =
        authorize_params(client_id, challenge, %{"redirect_uri" => "http://127.0.0.1:1/other"})

      conn = build_conn() |> log_in_user(user) |> get("/oauth/authorize", query)
      assert conn.status == 400
      assert get_resp_header(conn, "location") == []
    end

    test "consent is remembered and a larger scope asks again", %{user: user} do
      client_id = register(build_conn()) |> json_response(201) |> Map.fetch!("client_id")
      {_verifier, challenge} = pkce()
      conn = build_conn() |> log_in_user(user)
      page = get(conn, "/oauth/authorize", authorize_params(client_id, challenge))

      post(conn, "/oauth/authorize", %{
        "consent_request" => consent_request(page),
        "action" => "approve"
      })

      same = get(conn, "/oauth/authorize", authorize_params(client_id, challenge))
      assert redirected_to(same, 302) =~ "code="

      more =
        get(
          conn,
          "/oauth/authorize",
          authorize_params(client_id, challenge, %{"scope" => "read write offline_access"})
        )

      assert html_response(more, 200) =~ "oauth-approve"
    end
  end

  describe "token" do
    setup do
      %{user: user_fixture()}
    end

    test "full PKCE flow ends in a JWT access token and a rotating refresh token", %{user: user} do
      {client_id, verifier, code} = approved_code(user)
      body = exchange(client_id, verifier, code) |> json_response(200)

      assert body["token_type"] |> String.downcase() == "bearer"
      assert body["expires_in"] == 900
      assert body["refresh_token"]
      assert length(String.split(body["access_token"], ".")) == 3

      refreshed =
        token(%{
          "grant_type" => "refresh_token",
          "client_id" => client_id,
          "refresh_token" => body["refresh_token"]
        })
        |> json_response(200)

      assert refreshed["refresh_token"] != body["refresh_token"]
    end

    # The package issues refresh tokens by the client's registered grant types, not by scope.
    test "the issued access token works on /mcp as that user, limited by its scope", %{user: user} do
      {client_id, verifier, code} = approved_code(user, %{"scope" => "read"})

      jwt =
        exchange(client_id, verifier, code) |> json_response(200) |> Map.fetch!("access_token")

      assert IdavollWeb.McpHelpers.rpc(jwt, "tools/list").status == 200

      assert {:error, _} =
               IdavollWeb.McpHelpers.call_tool(jwt, "register_asset", %{
                 "title" => "Receipt checker script",
                 "summary" => "Checks receipts against the travel policy",
                 "kind" => "script",
                 "source" => "inline_text",
                 "content" => "print('ok')"
               })
    end

    # The package issues refresh tokens by the client's registered grant types, not by scope.
    test "no refresh token for a client that did not register the refresh_token grant", %{
      user: user
    } do
      {client_id, verifier, code} =
        approved_code(user, %{}, %{"grant_types" => ["authorization_code"]})

      body = exchange(client_id, verifier, code) |> json_response(200)
      refute body["refresh_token"]
    end

    test "a grant without offline_access gets no refresh token", %{user: user} do
      {client_id, verifier, code} = approved_code(user, %{"scope" => "read"})
      body = exchange(client_id, verifier, code) |> json_response(200)
      refute Map.has_key?(body, "refresh_token")

      {:ok, %{rows: [[count]]}} =
        Idavoll.Repo.query(
          "SELECT count(*) FROM oauth_refresh_tokens WHERE client_id = $1 AND revoked_at IS NULL",
          [
            Ecto.UUID.dump!(client_id)
          ]
        )

      assert count == 0
    end

    test "a code is useless after the app is disconnected", %{user: user} do
      {client_id, verifier, code} = approved_code(user)

      assert :ok =
               Idavoll.Accounts.disconnect_app(
                 Idavoll.AccountsFixtures.scope_for(user),
                 client_id
               )

      assert exchange(client_id, verifier, code).status == 400
    end

    test "a code is refused when the consent behind it is gone", %{user: user} do
      {client_id, verifier, code} = approved_code(user)

      Idavoll.Repo.query!("DELETE FROM oauth_consents WHERE client_id = $1", [
        Ecto.UUID.dump!(client_id)
      ])

      assert exchange(client_id, verifier, code).status == 400
    end

    test "a code broader than the current consent is refused", %{user: user} do
      {client_id, verifier, code} = approved_code(user, %{"scope" => "read write"})

      Idavoll.Repo.query!("UPDATE oauth_consents SET scope = 'read' WHERE client_id = $1", [
        Ecto.UUID.dump!(client_id)
      ])

      assert exchange(client_id, verifier, code).status == 400
    end

    test "a rotation leaves exactly one live successor in the family", %{user: user} do
      {client_id, verifier, code} = approved_code(user)
      first = exchange(client_id, verifier, code) |> json_response(200)

      token(%{
        "grant_type" => "refresh_token",
        "client_id" => client_id,
        "refresh_token" => first["refresh_token"]
      })
      |> json_response(200)

      {:ok, %{rows: [[live, total]]}} =
        Idavoll.Repo.query(
          "SELECT count(*) FILTER (WHERE rotated_to_id IS NULL AND revoked_at IS NULL), count(*) FROM oauth_refresh_tokens WHERE client_id = $1",
          [Ecto.UUID.dump!(client_id)]
        )

      assert {live, total} == {1, 2}
    end

    test "wrong verifier, reused code and wrong redirect URI are rejected", %{user: user} do
      {client_id, _verifier, code} = approved_code(user)

      assert exchange(client_id, "wrong-verifier-wrong-verifier-wrong-verifier-1", code).status ==
               400

      {client_id, verifier, code} = approved_code(user)
      assert exchange(client_id, verifier, code).status == 200
      assert exchange(client_id, verifier, code).status == 400

      {client_id, verifier, code} = approved_code(user)

      assert exchange(client_id, verifier, code, %{"redirect_uri" => "http://127.0.0.1:1/other"}).status ==
               400
    end

    test "an expired code is rejected", %{user: user} do
      {client_id, verifier, code} = approved_code(user)

      Idavoll.Repo.query!(
        "UPDATE oauth_authorization_codes SET expires_at = now() - interval '1 minute' WHERE id = $1",
        [Ecto.UUID.dump!(code)]
      )

      assert exchange(client_id, verifier, code).status == 400
    end

    test "reusing a rotated refresh token revokes the whole family", %{user: user} do
      {client_id, verifier, code} = approved_code(user)
      first = exchange(client_id, verifier, code) |> json_response(200)

      refresh =
        &token(%{
          "grant_type" => "refresh_token",
          "client_id" => client_id,
          "refresh_token" => &1
        })

      second = refresh.(first["refresh_token"]) |> json_response(200)
      assert refresh.(first["refresh_token"]).status == 400
      assert refresh.(second["refresh_token"]).status == 400
    end

    test "disconnecting the app blocks the next refresh", %{user: user} do
      {client_id, verifier, code} = approved_code(user)
      body = exchange(client_id, verifier, code) |> json_response(200)

      assert :ok =
               Idavoll.Accounts.disconnect_app(
                 Idavoll.AccountsFixtures.scope_for(user),
                 client_id
               )

      assert token(%{
               "grant_type" => "refresh_token",
               "client_id" => client_id,
               "refresh_token" => body["refresh_token"]
             }).status == 400
    end

    test "revoke makes a refresh token unusable", %{user: user} do
      {client_id, verifier, code} = approved_code(user)
      body = exchange(client_id, verifier, code) |> json_response(200)

      assert post(build_conn(), "/oauth/revoke", %{
               "token" => body["refresh_token"],
               "client_id" => client_id
             }).status == 200

      assert token(%{
               "grant_type" => "refresh_token",
               "client_id" => client_id,
               "refresh_token" => body["refresh_token"]
             }).status == 400
    end
  end
end
