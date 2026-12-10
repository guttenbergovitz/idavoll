defmodule IdavollWeb.McpRateLimitTest do
  # Changes application env, so not async.
  use IdavollWeb.ConnCase, async: false

  import Idavoll.AccountsFixtures
  import IdavollWeb.McpHelpers

  setup do
    Application.put_env(:idavoll, :mcp_rate_limits, per_token: 3, per_ip: 2)
    on_exit(fn -> Application.delete_env(:idavoll, :mcp_rate_limits) end)
  end

  test "requests above the per-token limit get 429 (S10)" do
    secret = token(user_fixture(), [:read])
    statuses = for _ <- 1..5, do: rpc(secret, "tools/list", %{}).status
    assert Enum.take(statuses, 3) == [200, 200, 200]
    assert List.last(statuses) == 429
  end

  test "repeated bad tokens from one address are throttled before lookup (T11)" do
    ip = unique_ip()
    statuses = for i <- 1..4, do: rpc("idv_guess#{i}", "tools/list", %{}, ip).status
    assert Enum.take(statuses, 2) == [401, 401]
    assert List.last(statuses) == 429
  end
end
