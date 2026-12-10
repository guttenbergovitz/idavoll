defmodule IdavollWeb.SharingFlowTest do
  use IdavollWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Accounts

  # Spec 0003, criterion 5: one employee publishes a snippet, another finds it and uses it.
  test "A registers and shares a snippet, B finds and opens it, C outside the team cannot" do
    admin = admin_fixture()
    team = team_fixture(admin, "Finance")
    a = user_fixture(display_name: "Ada")
    b = user_fixture(display_name: "Ben")
    c = user_fixture(display_name: "Cleo")
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, a.email)
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, b.email)

    conn_a = build_conn() |> log_in_user(a)
    {:ok, register, _} = live(conn_a, ~p"/assets/new")

    {:error, {:live_redirect, %{to: "/assets/" <> id}}} =
      register
      |> form("#register-form",
        asset: %{
          "title" => "Receipt checker script",
          "summary" => "Checks receipts against the travel policy",
          "asset_type" => "script",
          "content" => "print('checked')",
          "execution_environment" => "user_machine"
        }
      )
      |> render_submit()

    {:ok, page, _} = live(conn_a, ~p"/assets/#{id}")
    page |> form("#share-form", %{"team_ids" => [team.id]}) |> render_submit()
    assert has_element?(page, "#asset-visibility", "Shared")

    conn_b = build_conn() |> log_in_user(b)
    {:ok, discover, _} = live(conn_b, ~p"/discover")

    discover
    |> form("#discover-search", search: %{"q" => "receipt", "type" => ""})
    |> render_change()

    assert has_element?(discover, "#assets-#{id}", "Receipt checker script")
    assert has_element?(discover, "#assets-#{id}", "Ada")

    {:ok, opened, _} = live(conn_b, ~p"/assets/#{id}")
    assert has_element?(opened, "#asset-snippet", "print('checked')")
    assert has_element?(opened, "#copy-content")
    refute has_element?(opened, "#share-form")
    refute has_element?(opened, "#edit-asset")

    conn_c = build_conn() |> log_in_user(c)
    {:ok, discover_c, _} = live(conn_c, ~p"/discover?q=receipt")
    refute has_element?(discover_c, "#assets-#{id}")
    assert {:error, {:live_redirect, %{to: "/"}}} = live(conn_c, ~p"/assets/#{id}")
  end

  test "unticking every team makes the asset private again" do
    admin = admin_fixture()
    team = team_fixture(admin)
    a = user_fixture()
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, a.email)

    {:ok, asset} =
      Idavoll.Catalogue.register_asset(scope_for(a), %{
        title: "Shared then private",
        summary: "Toggle test",
        asset_type: :other,
        registered_via: :web_form,
        source_kind: :none
      })

    {:ok, _} = Idavoll.Catalogue.share(scope_for(a), asset, [team.id])
    {:ok, page, _} = build_conn() |> log_in_user(a) |> live(~p"/assets/#{asset.id}")
    page |> form("#share-form", %{"team_ids" => []}) |> render_submit()
    assert has_element?(page, "#asset-visibility", "Private")
  end

  test "Discover requires sign-in" do
    assert {:error, {:redirect, %{to: "/sign-in"}}} = live(build_conn(), ~p"/discover")
  end
end
