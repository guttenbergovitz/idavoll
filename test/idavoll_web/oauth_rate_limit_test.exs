defmodule IdavollWeb.OAuthRateLimitTest do
  # Changes application env, so not async.
  use IdavollWeb.ConnCase, async: false

  import IdavollWeb.McpHelpers, only: [unique_ip: 0]

  setup do
    original = Application.get_env(:idavoll, :oauth_rate_limits)
    Application.put_env(:idavoll, :oauth_rate_limits, register: 2, token: 2)
    on_exit(fn -> Application.put_env(:idavoll, :oauth_rate_limits, original) end)
    %{conn: %{build_conn() | remote_ip: unique_ip()}}
  end

  test "registration is throttled per address", %{conn: conn} do
    body = %{"client_name" => "App", "redirect_uris" => ["https://example.com/cb"]}

    statuses =
      for _ <- 1..3 do
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/oauth/register", body)
        |> Map.fetch!(:status)
      end

    assert statuses == [201, 201, 429]
  end

  test "the token endpoint is throttled per address", %{conn: conn} do
    statuses =
      for _ <- 1..3 do
        post(conn, "/oauth/token", %{
          "grant_type" => "refresh_token",
          "refresh_token" => "x",
          "client_id" => "y"
        }).status
      end

    assert List.last(statuses) == 429
    assert Enum.all?(Enum.take(statuses, 2), &(&1 != 429))
  end
end
