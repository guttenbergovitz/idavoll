defmodule IdavollWeb.GovernanceFollowUpsLiveTest do
  # Bead idavoll-2be.26 on the governance pages.
  use IdavollWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue

  setup %{conn: conn} do
    owner = user_fixture()
    admin = admin_fixture(display_name: "Ada Admin")

    {:ok, asset} =
      Catalogue.register_asset(scope_for(owner), %{
        title: "Payroll helper script",
        summary: "Calculates the monthly payroll export",
        asset_type: :script,
        registered_via: :snippet,
        source_kind: :inline_text,
        content: "secret_value = 42",
        access_methods: [%{kind: :copy_content, label: "Copy"}]
      })

    %{conn: log_in_user(conn, admin), admin: admin, owner: owner, asset: asset}
  end

  test "opening content records a view, and ending access hides it again", %{
    conn: conn,
    asset: asset
  } do
    {:ok, view, _} = live(conn, ~p"/governance/assets/#{asset.id}")

    view
    |> form("#governance-open-form", access: %{reason: "Security review ticket 123"})
    |> render_submit()

    assert has_element?(view, "#governance-content")
    [access] = elem(Catalogue.list_governance_accesses(scope_for(admin_of(view)), asset.id), 1)
    assert has_element?(view, "#governance-access-#{access.id}-reads", "Read 1 time: view")

    view |> element("#governance-end-access") |> render_click()
    refute has_element?(view, "#governance-content")
    assert has_element?(view, "#governance-open-form")
    assert has_element?(view, "#governance-access-#{access.id}-revoked", "Ended early")
    assert has_element?(view, "#governance-access-#{access.id}-revoked", "Ada Admin")
  end

  test "an administrator ends a colleague's open access", %{conn: conn, asset: asset} do
    colleague = scope_for(admin_fixture())
    {:ok, grant} = Catalogue.open_governance_access(colleague, asset.id, "Colleague review 42")

    {:ok, view, _} = live(conn, ~p"/governance/assets/#{asset.id}")
    view |> element("#governance-revoke-#{grant.id}") |> render_click()

    assert {:error, :not_found} = Catalogue.governance_content(colleague, asset.id)
    refute has_element?(view, "#governance-revoke-#{grant.id}")
  end

  test "a grant that was never used says so", %{conn: conn, asset: asset} do
    colleague = scope_for(admin_fixture())
    {:ok, grant} = Catalogue.open_governance_access(colleague, asset.id, "Colleague review 42")
    {:ok, view, _} = live(conn, ~p"/governance/assets/#{asset.id}")
    assert has_element?(view, "#governance-access-#{grant.id}-reads", "Content not read")
  end

  test "the overview pages through more than fifty assets", %{conn: conn, owner: owner} do
    for i <- 1..55 do
      {:ok, _} =
        Catalogue.register_asset(scope_for(owner), %{
          title: "Asset number #{i}",
          summary: "One of many",
          asset_type: :web_app,
          registered_via: :web_form,
          source_kind: :none
        })
    end

    {:ok, view, _} = live(conn, ~p"/governance")
    assert has_element?(view, "#governance-count", "56 assets")
    assert has_element?(view, "#governance-page-number", "Page 1 of 2")
    assert has_element?(view, "#governance-previous[disabled]")

    view |> element("#governance-next") |> render_click()
    assert has_element?(view, "#governance-page-number", "Page 2 of 2")
    assert has_element?(view, "#governance-next[disabled]")

    view
    |> form("#governance-filters", filters: %{"lifecycle" => "retired"})
    |> render_change()

    refute has_element?(view, "#governance-pages")
  end

  defp admin_of(view), do: :sys.get_state(view.pid).socket.assigns.current_scope.user
end
