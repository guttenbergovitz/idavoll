defmodule IdavollWeb.PlatformWarningLiveTest do
  use IdavollWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue

  # Spec 0011, section 2: platform choice, prohibited warning, blocking, review note.

  setup %{conn: conn} do
    user = user_fixture()
    admin = admin_fixture()
    {:ok, platforms} = Catalogue.list_platforms(scope_for(admin))
    by_key = Map.new(platforms, &{&1.key, &1})
    %{conn: log_in_user(conn, user), user: user, admin: scope_for(admin), platforms: by_key}
  end

  defp register_form(view, platform) do
    form(view, "#register-form",
      asset: %{
        "title" => "Expense checker",
        "summary" => "Checks expenses",
        "asset_type" => "script",
        "content" => "print('ok')",
        "platform_id" => platform.id
      }
    )
  end

  test "the platform select is grouped and shows the chosen platform", %{
    conn: conn,
    platforms: platforms
  } do
    {:ok, view, _} = live(conn, ~p"/assets/new")
    assert has_element?(view, "#asset_platform_id optgroup[label='AI assistants']")
    assert has_element?(view, "#asset_platform_id option", "Claude")

    render_change(register_form(view, platforms["claude"]))
    assert has_element?(view, "#asset_platform_id option[selected]", "Claude")
  end

  test "a review platform shows a note, not a warning", %{conn: conn, platforms: platforms} do
    {:ok, view, _} = live(conn, ~p"/assets/new")
    refute has_element?(view, "#platform-note")
    render_change(register_form(view, platforms["other"]))
    assert has_element?(view, "#platform-note")
    refute has_element?(view, "#platform-warning")
  end

  test "a prohibited platform warns first, then saves anyway", %{
    conn: conn,
    user: user,
    admin: admin,
    platforms: platforms
  } do
    {:ok, _} = Catalogue.set_platform_status(admin, platforms["bolt"], :prohibited)
    {:ok, view, _} = live(conn, ~p"/assets/new")

    render_submit(register_form(view, platforms["bolt"]))
    assert has_element?(view, "#platform-warning", "Bolt is a prohibited platform")
    assert has_element?(view, "#confirm-platform-save")
    assert {:ok, []} = Catalogue.list_my_assets(scope_for(user))

    assert {:error, {:live_redirect, %{to: "/assets/" <> _}}} =
             view
             |> register_form(platforms["bolt"])
             |> render_submit(%{"asset" => %{"confirm_platform_risk" => "true"}})

    assert {:ok, [asset]} = Catalogue.list_my_assets(scope_for(user))
    assert asset.platform_id == platforms["bolt"].id
  end

  test "Edit dismisses the platform warning without saving", %{
    conn: conn,
    user: user,
    admin: admin,
    platforms: platforms
  } do
    {:ok, _} = Catalogue.set_platform_status(admin, platforms["bolt"], :prohibited)
    {:ok, view, _} = live(conn, ~p"/assets/new")
    render_submit(register_form(view, platforms["bolt"]))

    view |> element("#dismiss-platform-warning") |> render_click()
    refute has_element?(view, "#platform-warning")
    assert {:ok, []} = Catalogue.list_my_assets(scope_for(user))
  end

  test "a blocked platform shows an error and saves nothing even when confirmed", %{
    conn: conn,
    user: user,
    admin: admin,
    platforms: platforms
  } do
    {:ok, bolt} = Catalogue.set_platform_status(admin, platforms["bolt"], :prohibited)
    {:ok, _} = Catalogue.set_platform_blocking(admin, bolt, true)
    {:ok, view, _} = live(conn, ~p"/assets/new")

    html =
      view
      |> register_form(platforms["bolt"])
      |> render_submit(%{"asset" => %{"confirm_platform_risk" => "true"}})

    assert html =~ "blocked by your governance team"
    refute has_element?(view, "#platform-warning")
    assert {:ok, []} = Catalogue.list_my_assets(scope_for(user))
  end

  test "editing: moving to a prohibited platform asks, other edits do not", %{
    conn: conn,
    user: user,
    admin: admin,
    platforms: platforms
  } do
    {:ok, _} = Catalogue.set_platform_status(admin, platforms["bolt"], :prohibited)

    {:ok, asset} =
      Catalogue.register_asset(scope_for(user), %{
        "title" => "Notes bot",
        "summary" => "Keeps notes",
        "asset_type" => "script",
        "source_kind" => "none",
        "registered_via" => "web_form",
        "platform_id" => platforms["claude"].id
      })

    {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}/edit")
    assert has_element?(view, "#asset_platform_id option[selected]", "Claude")

    view
    |> form("#edit-asset-form", asset: %{"platform_id" => platforms["bolt"].id})
    |> render_submit()

    assert has_element?(view, "#platform-warning")

    assert {:error, {:live_redirect, _}} =
             view
             |> form("#edit-asset-form", asset: %{"platform_id" => platforms["bolt"].id})
             |> render_submit(%{"asset" => %{"confirm_platform_risk" => "true"}})

    assert {:ok, moved} = Catalogue.get_asset(scope_for(user), asset.id)
    assert moved.platform_id == platforms["bolt"].id
  end
end
