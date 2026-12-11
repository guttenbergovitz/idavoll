defmodule IdavollWeb.GovernancePlatformsLiveTest do
  use IdavollWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue

  # Spec 0011, sections 1 and 2.4: platform administration, flag and filters.

  setup do
    admin = admin_fixture()
    owner = user_fixture()
    {:ok, platforms} = Catalogue.list_platforms(scope_for(admin))
    by_key = Map.new(platforms, &{&1.key, &1})

    register = fn title, key ->
      {:ok, asset} =
        Catalogue.register_asset(scope_for(owner), %{
          title: title,
          summary: "Does things",
          asset_type: :script,
          registered_via: :snippet,
          source_kind: :inline_text,
          content: "print(1)",
          platform_id: by_key[key].id
        })

      asset
    end

    %{admin: admin, owner: owner, platforms: by_key, register: register}
  end

  test "a member is sent away from the platform page", %{conn: conn} do
    conn = log_in_user(conn, user_fixture())
    assert {:error, {:live_redirect, %{to: "/"}}} = live(conn, ~p"/governance/platforms")
  end

  test "the page lists platforms and an admin changes status and blocking", %{
    conn: conn,
    admin: admin,
    platforms: platforms
  } do
    {:ok, view, _} = live(log_in_user(conn, admin), ~p"/governance/platforms")
    assert has_element?(view, "#platform-#{platforms["claude"].id}")

    view
    |> form("#status-form-#{platforms["bolt"].id}", platform: %{status: "prohibited"})
    |> render_change()

    assert {:ok, list} = Catalogue.list_platforms(scope_for(admin))
    assert Enum.find(list, &(&1.key == "bolt")).status == :prohibited

    view |> element("#block-#{platforms["bolt"].id}") |> render_click()

    assert Enum.find(elem(Catalogue.list_platforms(scope_for(admin)), 1), &(&1.key == "bolt")).block_registration
  end

  test "an admin adds a custom platform", %{conn: conn, admin: admin} do
    {:ok, view, _} = live(log_in_user(conn, admin), ~p"/governance/platforms")

    view |> form("#add-platform-form", platform: %{name: "Acme Studio"}) |> render_submit()
    assert has_element?(view, "[id^='platform-']", "Acme Studio")

    assert {:ok, list} = Catalogue.list_platforms(scope_for(admin))
    assert Enum.any?(list, &(&1.key == "acme-studio" and &1.status == :review))
  end

  test "the flag follows the platform status and the filters work", %{
    conn: conn,
    admin: admin,
    platforms: platforms,
    register: register
  } do
    on_bolt = register.("Bolt app", "bolt")
    on_claude = register.("Claude prompt", "claude")

    {:ok, view, _} = live(log_in_user(conn, admin), ~p"/governance")
    assert has_element?(view, "#governance-asset-#{on_bolt.id}", "Bolt")
    refute has_element?(view, "#flag-#{on_bolt.id}")

    {:ok, _} = Catalogue.set_platform_status(scope_for(admin), platforms["bolt"], :prohibited)
    {:ok, view, _} = live(log_in_user(conn, admin), ~p"/governance")
    assert has_element?(view, "#flag-#{on_bolt.id}")
    refute has_element?(view, "#flag-#{on_claude.id}")

    view |> form("#governance-filters", filters: %{flagged: "true"}) |> render_change()
    assert has_element?(view, "#governance-asset-#{on_bolt.id}")
    refute has_element?(view, "#governance-asset-#{on_claude.id}")

    view
    |> form("#governance-filters", filters: %{flagged: "", platform_id: platforms["claude"].id})
    |> render_change()

    assert has_element?(view, "#governance-asset-#{on_claude.id}")
    refute has_element?(view, "#governance-asset-#{on_bolt.id}")

    {:ok, _} = Catalogue.set_platform_status(scope_for(admin), platforms["bolt"], :allowed)
    {:ok, view, _} = live(log_in_user(conn, admin), ~p"/governance")
    refute has_element?(view, "#flag-#{on_bolt.id}")
  end

  test "the governance asset page and the owner's page show the platform", %{
    conn: conn,
    admin: admin,
    owner: owner,
    register: register
  } do
    asset = register.("Claude prompt", "claude")

    {:ok, view, _} = live(log_in_user(conn, admin), ~p"/governance/assets/#{asset.id}")
    assert has_element?(view, "#governance-platform", "Claude")

    {:ok, view, _} = live(log_in_user(conn, owner), ~p"/assets/#{asset.id}")
    assert has_element?(view, "#asset-platform", "Claude")
  end
end
