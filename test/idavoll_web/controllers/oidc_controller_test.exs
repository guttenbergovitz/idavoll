defmodule IdavollWeb.OidcControllerTest do
  # Changes application env, so it cannot run concurrently with other tests.
  use IdavollWeb.ConnCase, async: false

  alias Idavoll.OidcTestKeys

  @issuer "https://idp.example"
  @config %{
    issuer: @issuer,
    client_id: "idavoll-client",
    client_secret: "secret",
    provider_label: "Example SSO",
    allowed_domains: [],
    auto_provision: true
  }

  setup do
    {key, jwk} = OidcTestKeys.generate("RS256", "k1")
    test_pid = self()

    stub = fn conn ->
      case conn.request_path do
        "/.well-known/openid-configuration" ->
          Req.Test.json(conn, %{
            "issuer" => @issuer,
            "authorization_endpoint" => @issuer <> "/authorize",
            "token_endpoint" => @issuer <> "/token",
            "jwks_uri" => @issuer <> "/keys"
          })

        "/token" ->
          send(test_pid, :token_requested)
          Req.Test.json(conn, %{"id_token" => :persistent_term.get({__MODULE__, :id_token}, nil)})

        "/keys" ->
          Req.Test.json(conn, %{"keys" => [jwk]})
      end
    end

    Application.put_env(:idavoll, :oidc, @config)
    Application.put_env(:idavoll, :oidc_req_options, plug: stub)

    on_exit(fn ->
      Application.put_env(:idavoll, :oidc, nil)
      Application.delete_env(:idavoll, :oidc_req_options)
      :persistent_term.erase({__MODULE__, :id_token})
    end)

    %{key: key}
  end

  defp start_login(conn) do
    conn = get(conn, ~p"/auth/oidc/login")
    location = redirected_to(conn, 302)
    assert String.starts_with?(location, @issuer <> "/authorize?")
    query = location |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()
    assert query["code_challenge_method"] == "S256"
    {conn, query}
  end

  defp signed_token(key, nonce, extra \\ %{}) do
    %{
      "iss" => @issuer,
      "aud" => "idavoll-client",
      "exp" => System.system_time(:second) + 300,
      "nonce" => nonce,
      "sub" => "subject-1",
      "email" => "jan@corp.example",
      "email_verified" => true,
      "name" => "Jan Kowalski"
    }
    |> Map.merge(extra)
    |> OidcTestKeys.sign("RS256", "k1", key)
  end

  test "login and callback are rate limited per address (review F2)", %{conn: conn} do
    Application.put_env(:idavoll, :oidc_rate_limit, 3)
    on_exit(fn -> Application.put_env(:idavoll, :oidc_rate_limit, 10_000) end)
    conn = %{conn | remote_ip: {10, 77, 0, System.unique_integer([:positive]) |> rem(250)}}

    for _ <- 1..3, do: assert(redirected_to(get(conn, ~p"/auth/oidc/login"), 302))

    limited = get(recycle(conn), ~p"/auth/oidc/login")
    assert response(limited, 429) =~ "Too many"
    assert get_resp_header(limited, "retry-after") == ["60"]

    callback = get(recycle(conn), ~p"/auth/oidc/callback", %{"state" => "x", "code" => "c"})
    assert response(callback, 429)
  end

  test "the session cookie is encrypted, so state and nonce are not readable (review F12)", %{
    conn: conn
  } do
    {conn, query} = start_login(conn)
    cookie = conn.resp_cookies["_idavoll_key"]
    assert String.starts_with?(cookie.value, "XCP.")
    refute cookie.value =~ query["state"]
    assert cookie.max_age == 14 * 24 * 60 * 60
    refute Map.get(cookie, :http_only) == false
  end

  test "sign-in page offers the configured provider", %{conn: conn} do
    assert conn |> get(~p"/sign-in") |> html_response(200) =~ "Continue with Example SSO"
  end

  test "full flow signs in a user with a correctly signed ID token", %{conn: conn, key: key} do
    {conn, query} = start_login(conn)
    :persistent_term.put({__MODULE__, :id_token}, signed_token(key, query["nonce"]))

    conn =
      conn
      |> recycle()
      |> get(~p"/auth/oidc/callback", %{"state" => query["state"], "code" => "c"})

    assert redirected_to(conn) == ~p"/discover"
    assert get_session(conn, :user_token)
    assert Idavoll.Accounts.get_user_by_email("jan@corp.example").oidc_subject == "subject-1"
  end

  test "a wrong state is rejected before any token exchange (S6)", %{conn: conn} do
    {conn, _query} = start_login(conn)

    conn =
      conn |> recycle() |> get(~p"/auth/oidc/callback", %{"state" => "forged", "code" => "c"})

    assert redirected_to(conn) == ~p"/sign-in"
    refute get_session(conn, :user_token)
    refute_received :token_requested
  end

  test "a replayed nonce is rejected (S6)", %{conn: conn, key: key} do
    {conn, query} = start_login(conn)
    :persistent_term.put({__MODULE__, :id_token}, signed_token(key, "old-nonce"))

    conn =
      conn
      |> recycle()
      |> get(~p"/auth/oidc/callback", %{"state" => query["state"], "code" => "c"})

    assert redirected_to(conn) == ~p"/sign-in"
    refute get_session(conn, :user_token)
  end

  test "a token signed by an unknown key is rejected", %{conn: conn} do
    {other_key, _} = OidcTestKeys.generate("RS256", "k1")
    {conn, query} = start_login(conn)
    :persistent_term.put({__MODULE__, :id_token}, signed_token(other_key, query["nonce"]))

    conn =
      conn
      |> recycle()
      |> get(~p"/auth/oidc/callback", %{"state" => query["state"], "code" => "c"})

    assert redirected_to(conn) == ~p"/sign-in"
    refute get_session(conn, :user_token)
  end

  test "a callback without a started login is rejected", %{conn: conn} do
    conn =
      conn
      |> init_test_session(%{})
      |> get(~p"/auth/oidc/callback", %{"state" => "x", "code" => "c"})

    assert redirected_to(conn) == ~p"/sign-in"
  end

  test "a discovery document for another issuer is refused (review F4)", %{conn: conn} do
    Application.put_env(:idavoll, :oidc, %{@config | issuer: "https://other-idp.example"})
    conn = get(conn, ~p"/auth/oidc/login")
    assert redirected_to(conn) == ~p"/sign-in"
  end

  test "provider error text is never logged verbatim (review F10)", %{conn: conn} do
    log =
      ExUnit.CaptureLog.capture_log(fn ->
        get(conn, ~p"/auth/oidc/callback", %{"error" => String.duplicate("injected ", 2000)})
      end)

    refute log =~ "injected"
    assert log =~ "{:provider_error, :other}"
  end
end
