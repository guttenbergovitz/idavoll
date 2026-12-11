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

  describe "connected apps (spec 0008, section 3)" do
    test "lists the apps the person connected, and disconnecting blocks the next refresh" do
      user = user_fixture()
      other = user_fixture()
      client = connected_app_fixture(user, "Claude <b>Desktop</b>")
      theirs = connected_app_fixture(other, "Their app")

      {:ok, view, html} = live(log_in_user(build_conn(), user), ~p"/tokens")

      assert has_element?(view, "#connected-apps")
      assert has_element?(view, "#connected-app-#{client.id}")
      refute has_element?(view, "#connected-app-#{theirs.id}")
      assert html =~ "Claude &lt;b&gt;Desktop&lt;/b&gt;"
      assert has_element?(view, "#connected-apps-note", "15 minutes")

      view |> element("#disconnect-#{client.id}") |> render_click()

      refute has_element?(view, "#connected-app-#{client.id}")
      assert has_element?(view, "#connected-apps-empty")
      assert Idavoll.Accounts.list_connected_apps(scope_for(other)) != []
    end

    test "a crafted disconnect for someone else's app is refused" do
      user = user_fixture()
      other = user_fixture()
      theirs = connected_app_fixture(other, "Their app")
      {:ok, view, _} = live(log_in_user(build_conn(), user), ~p"/tokens")

      render_hook(view, "disconnect", %{"id" => theirs.id})

      assert render(view) =~ "cannot be disconnected"
      assert [_] = Idavoll.Accounts.list_connected_apps(scope_for(other))
    end
  end

  test "requires sign-in" do
    assert {:error, {:redirect, %{to: "/sign-in"}}} = live(build_conn(), ~p"/tokens")
  end
end
