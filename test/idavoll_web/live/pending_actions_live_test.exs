defmodule IdavollWeb.PendingActionsLiveTest do
  use IdavollWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue
  alias Idavoll.Accounts.Scope

  # Spec 0005, section 3, criterion 2: the owner confirms or declines on the asset page.
  test "the owner confirms one assistant request and declines another", %{conn: conn} do
    owner = user_fixture()

    {:ok, asset} =
      Catalogue.register_asset(scope_for(owner), %{
        title: "Receipt checker script",
        summary: "Checks receipts against the travel policy",
        asset_type: :script,
        registered_via: :snippet,
        source_kind: :inline_text,
        content: "print('ok')",
        access_methods: [%{kind: :copy_content, label: "Copy"}]
      })

    mcp = Scope.for_user(owner, :mcp)
    {:ok, retire} = Catalogue.request_action(mcp, asset, :retire, %{})
    {:ok, private} = Catalogue.request_action(mcp, asset, :share_with_teams, %{"team_ids" => []})

    {:ok, view, _} = conn |> log_in_user(owner) |> live(~p"/assets/#{asset.id}")
    assert has_element?(view, "#pending-#{retire.id}")

    view |> element("#decline-#{private.id}") |> render_click()
    refute has_element?(view, "#pending-#{private.id}")

    view |> element("#confirm-#{retire.id}") |> render_click()
    refute has_element?(view, "#pending-actions")
    assert has_element?(view, "#asset-lifecycle", "retired")

    stranger_conn = build_conn() |> log_in_user(user_fixture())
    assert {:error, {:live_redirect, _}} = live(stranger_conn, ~p"/assets/#{asset.id}")
  end
end
