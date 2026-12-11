defmodule IdavollWeb.SecretWarningLiveTest do
  use IdavollWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue

  @leaky "AKIA" <> String.duplicate("K3", 8)

  setup %{conn: conn} do
    user = user_fixture()
    %{conn: log_in_user(conn, user), user: user}
  end

  defp register_form(view, content) do
    form(view, "#register-form",
      asset: %{
        "title" => "Backup script",
        "summary" => "Copies the shared folder",
        "asset_type" => "script",
        "content" => content
      }
    )
  end

  test "registering a secret warns first, keeps the values and then saves anyway", %{
    conn: conn,
    user: user
  } do
    {:ok, view, _} = live(conn, ~p"/assets/new")

    render_submit(register_form(view, "key = #{@leaky}"))
    assert has_element?(view, "#secret-warning", "Revoke the key at its provider")
    assert has_element?(view, "#secret-warning li", "AWS access key id")
    refute view |> element("#secret-warning") |> render() =~ @leaky
    assert has_element?(view, "#confirm-secret-save")
    assert has_element?(view, "#asset_content", "key = #{@leaky}")
    assert has_element?(view, "#asset_title[value='Backup script']")
    assert {:ok, []} = Catalogue.list_my_assets(scope_for(user))

    assert {:error, {:live_redirect, %{to: "/assets/" <> _}}} =
             view
             |> register_form("key = #{@leaky}")
             |> render_submit(%{"asset" => %{"confirm_secret_risk" => "true"}})

    assert {:ok, [_]} = Catalogue.list_my_assets(scope_for(user))
  end

  test "Edit dismisses the warning without saving", %{conn: conn, user: user} do
    {:ok, view, _} = live(conn, ~p"/assets/new")
    render_submit(register_form(view, "key = #{@leaky}"))

    view |> element("#dismiss-secret-warning") |> render_click()
    refute has_element?(view, "#secret-warning")
    assert {:ok, []} = Catalogue.list_my_assets(scope_for(user))
  end

  test "clean text registers without a warning", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/assets/new")

    assert {:error, {:live_redirect, _}} = render_submit(register_form(view, "print('hi')"))
  end

  describe "editing" do
    setup %{user: user} do
      {:ok, asset} =
        Catalogue.register_asset(scope_for(user), %{
          title: "Backup script",
          summary: "Copies the shared folder",
          asset_type: :script,
          registered_via: :snippet,
          source_kind: :inline_text,
          content: "echo hi"
        })

      %{asset: asset}
    end

    test "details with a secret warn and then save anyway", %{conn: conn, asset: asset} do
      {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}/edit")
      details = form(view, "#edit-asset-form", asset: %{"usage_notes" => "token = #{@leaky}"})

      render_submit(details)
      assert has_element?(view, "#edit-asset-form #secret-warning")
      assert has_element?(view, "#edit-asset-form #confirm-secret-save")

      assert {:error, {:live_redirect, _}} =
               render_submit(details, %{"asset" => %{"confirm_secret_risk" => "true"}})
    end

    test "a new revision with a secret warns and then saves anyway", %{
      conn: conn,
      user: user,
      asset: asset
    } do
      {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}/edit")
      content = form(view, "#edit-content-form", revision: %{"content" => "k = #{@leaky}"})

      render_submit(content)
      assert has_element?(view, "#edit-content-form #secret-warning")
      assert has_element?(view, "#revision_content", "k = #{@leaky}")
      {:ok, unchanged} = Catalogue.get_asset(scope_for(user), asset.id)
      assert length(unchanged.revisions) == 1

      assert {:error, {:live_redirect, _}} =
               render_submit(content, %{"revision" => %{"confirm_secret_risk" => "true"}})

      {:ok, saved} = Catalogue.get_asset(scope_for(user), asset.id)
      assert length(saved.revisions) == 2
    end
  end
end
