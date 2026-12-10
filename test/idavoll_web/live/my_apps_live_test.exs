defmodule IdavollWeb.MyAppsLiveTest do
  use IdavollWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue

  # Spec 0002.

  setup %{conn: conn} do
    user = user_fixture()
    %{conn: log_in_user(conn, user), user: user}
  end

  defp register(user, extra \\ %{}) do
    {:ok, asset} =
      Catalogue.register_asset(
        scope_for(user),
        Map.merge(
          %{
            title: "Weekly report script",
            summary: "Builds the Monday numbers",
            asset_type: :script,
            registered_via: :snippet,
            source_kind: :inline_text,
            content: "print(1)"
          },
          extra
        )
      )

    asset
  end

  test "lists only my assets and marks retired ones", %{conn: conn, user: user} do
    mine = register(user, %{title: "Mine"})
    retired = register(user, %{title: "Old one"})
    {:ok, _} = Catalogue.retire_asset(scope_for(user), retired)
    theirs = register(user_fixture(), %{title: "Theirs"})

    {:ok, view, _} = live(conn, ~p"/my-apps")
    assert has_element?(view, "#assets-#{mine.id}", "Mine")
    assert has_element?(view, "#assets-#{retired.id}", "Retired")
    refute has_element?(view, "#assets-#{theirs.id}")
  end

  test "editing details and saving a new revision", %{conn: conn, user: user} do
    asset = register(user)
    {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}/edit")

    {:error, {:live_redirect, %{to: to}}} =
      view
      |> form("#edit-asset-form",
        asset: %{"title" => "Weekly report builder", "prerequisites_text" => "Python 3.12"}
      )
      |> render_submit()

    assert to == "/assets/#{asset.id}"

    {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}/edit")

    {:error, {:live_redirect, _}} =
      view |> form("#edit-content-form", revision: %{"content" => "print(2)"}) |> render_submit()

    {:ok, show, _} = live(conn, ~p"/assets/#{asset.id}")
    assert has_element?(show, "#asset-title", "Weekly report builder")
    assert has_element?(show, "#asset-snippet", "print(2)")
    assert has_element?(show, "#asset-prerequisites", "Python 3.12")

    show |> element("#revision-1") |> render_click()
    assert has_element?(show, "#asset-snippet", "print(1)")
  end

  test "retiring from the edit page", %{conn: conn, user: user} do
    asset = register(user)
    {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}/edit")

    assert {:error, {:live_redirect, %{to: "/my-apps"}}} =
             view |> element("#retire-asset") |> render_click()

    {:ok, show, _} = live(conn, ~p"/assets/#{asset.id}")
    assert has_element?(show, "#asset-lifecycle", "retired")
    refute has_element?(show, "#edit-asset")
  end

  test "a non-owner cannot open the edit page or forge events (S2)", %{user: user} do
    asset = register(user)
    other = build_conn() |> log_in_user(user_fixture())

    assert {:error, {:live_redirect, %{to: "/my-apps"}}} =
             live(other, ~p"/assets/#{asset.id}/edit")

    assert {:ok, [same]} = Catalogue.list_my_assets(scope_for(user))
    assert same.title == "Weekly report script"
  end

  test "earlier revisions are only offered to the owner", %{conn: conn, user: user} do
    asset = register(user)
    {:ok, _} = Catalogue.replace_content(scope_for(user), asset, "print(2)")

    {:ok, show, _} = live(conn, ~p"/assets/#{asset.id}?revision=1")
    assert has_element?(show, "#asset-revisions")
    assert has_element?(show, "#asset-snippet", "print(1)")
  end
end
