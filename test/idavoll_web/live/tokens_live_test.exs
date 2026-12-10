defmodule IdavollWeb.TokensLiveTest do
  use IdavollWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  test "creating a token shows the secret once, and revoking it stops MCP access" do
    user = user_fixture()
    conn = log_in_user(build_conn(), user)
    {:ok, view, _} = live(conn, ~p"/tokens")

    view
    |> form("#token-form",
      token: %{"name" => "Claude Code", "scopes" => ["read"], "days" => "30"}
    )
    |> render_submit()

    assert has_element?(view, "#token-claude-command", "claude mcp add --transport http idavoll")

    secret =
      view
      |> element("#token-secret-value")
      |> render()
      |> then(&Regex.run(~r/idv_[A-Za-z0-9_-]+/, &1))
      |> hd()

    assert IdavollWeb.McpHelpers.rpc(secret, "tools/list").status == 200

    view |> element("#token-dismiss") |> render_click()
    refute has_element?(view, "#token-secret")

    {:ok, view, html} = live(conn, ~p"/tokens")
    refute html =~ secret
    {:ok, [token]} = Idavoll.Accounts.list_tokens(scope_for(user))
    view |> element("#revoke-#{token.id}") |> render_click()
    assert IdavollWeb.McpHelpers.rpc(secret, "tools/list").status == 401
  end

  test "requires sign-in" do
    assert {:error, {:redirect, %{to: "/sign-in"}}} = live(build_conn(), ~p"/tokens")
  end
end
