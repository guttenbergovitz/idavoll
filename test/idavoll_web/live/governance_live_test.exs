defmodule IdavollWeb.GovernanceLiveTest do
  use IdavollWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.{Catalogue, Repo}

  setup do
    owner = user_fixture()

    {:ok, asset} =
      Catalogue.register_asset(scope_for(owner), %{
        title: "Payroll helper script",
        summary: "Calculates the monthly payroll export",
        asset_type: :script,
        registered_via: :snippet,
        source_kind: :inline_text,
        content: "secret_value = 42"
      })

    %{owner: owner, asset: asset}
  end

  test "a member is sent away from /governance", %{conn: conn} do
    conn = log_in_user(conn, user_fixture())
    assert {:error, {:live_redirect, %{to: "/"}}} = live(conn, ~p"/governance")
  end

  test "an admin sees the index without content and the nav link", %{conn: conn, asset: asset} do
    conn = log_in_user(conn, admin_fixture())
    {:ok, view, _} = live(conn, ~p"/governance")
    assert has_element?(view, "#governance-assets #governance-asset-#{asset.id}")
    assert has_element?(view, "#nav-governance")
    refute render(view) =~ "secret_value"
  end

  test "content appears only after a reasoned grant", %{conn: conn, owner: owner, asset: asset} do
    {:ok, _} =
      Catalogue.replace_content(scope_for(owner), asset, "<script>window.alert('x')</script>")

    admin = admin_fixture()
    scope = scope_for(admin)
    conn = log_in_user(conn, admin)
    {:ok, view, _} = live(conn, ~p"/governance/assets/#{asset.id}")
    assert has_element?(view, "#governance-open-form")
    assert has_element?(view, "#governance-history")
    refute has_element?(view, "#governance-content")

    view |> form("#governance-open-form", access: %{reason: "short"}) |> render_submit()
    refute has_element?(view, "#governance-content")

    view
    |> form("#governance-open-form", access: %{reason: "Security review ticket 123"})
    |> render_submit()

    assert has_element?(view, "#governance-content")
    assert has_element?(view, "#governance-accesses")
    refute has_element?(view, "#governance-content script")
    assert has_element?(view, "#governance-content pre", "<script>window.alert('x')</script>")

    {:ok, [grant]} = Catalogue.list_governance_accesses(scope, asset.id)
    Repo.query!("ALTER TABLE governance_accesses DISABLE TRIGGER governance_accesses_append_only")

    Repo.query!(
      "UPDATE governance_accesses SET expires_at = now() - interval '1 minute', inserted_at = now() - interval '20 minutes' WHERE id = $1",
      [Ecto.UUID.dump!(grant.id)]
    )

    Repo.query!("ALTER TABLE governance_accesses ENABLE TRIGGER governance_accesses_append_only")
    send(view.pid, :governance_access_expired)
    render(view)
    refute has_element?(view, "#governance-content")
    assert has_element?(view, "#governance-open-form")
  end

  test "filters assets by visibility and lifecycle", %{conn: conn, asset: asset} do
    conn = log_in_user(conn, admin_fixture())
    {:ok, view, _} = live(conn, ~p"/governance")
    assert has_element?(view, "#governance-asset-#{asset.id}")

    view
    |> form("#governance-filters", filters: %{visibility: "private", lifecycle: "retired"})
    |> render_change()

    refute has_element?(view, "#governance-asset-#{asset.id}")
    assert has_element?(view, "#governance-empty")
  end

  describe "admin role revoked while a view is open" do
    defp demote(user), do: user |> Ecto.Changeset.change(role: :member) |> Repo.update!()

    test "the index loses its data on the next event", %{conn: conn, asset: asset} do
      admin = admin_fixture()
      {:ok, view, _} = live(log_in_user(conn, admin), ~p"/governance")
      assert has_element?(view, "#governance-asset-#{asset.id}")

      demote(admin)

      assert {:error, {:live_redirect, %{to: "/"}}} =
               view
               |> form("#governance-filters", filters: %{visibility: "private"})
               |> render_change()
    end

    test "open content is dropped on the expiry message", %{conn: conn, asset: asset} do
      admin = admin_fixture()
      {:ok, view, _} = live(log_in_user(conn, admin), ~p"/governance/assets/#{asset.id}")

      view
      |> form("#governance-open-form", access: %{reason: "Security review ticket 123"})
      |> render_submit()

      assert has_element?(view, "#governance-content")
      demote(admin)

      send(view.pid, :governance_access_expired)
      assert_redirect(view, "/")
    end

    test "the periodic session check revokes a demoted admin", %{conn: conn, asset: asset} do
      admin = admin_fixture()
      {:ok, view, _} = live(log_in_user(conn, admin), ~p"/governance/assets/#{asset.id}")
      demote(admin)

      send(view.pid, :check_session)
      assert_redirect(view, "/")
    end

    test "a disabled admin cannot act on an open view", %{conn: conn, asset: asset} do
      admin = admin_fixture()
      {:ok, view, _} = live(log_in_user(conn, admin), ~p"/governance/assets/#{asset.id}")
      admin |> Ecto.Changeset.change(status: :disabled) |> Repo.update!()

      view
      |> form("#governance-open-form", access: %{reason: "Security review ticket 123"})
      |> render_submit()

      assert_redirect(view, "/")
      assert {:ok, []} = Catalogue.list_governance_accesses(scope_for(admin_fixture()), asset.id)
    end
  end
end
