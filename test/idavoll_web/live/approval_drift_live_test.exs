defmodule IdavollWeb.ApprovalDriftLiveTest do
  use IdavollWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Accounts
  alias Idavoll.Accounts.Scope
  alias Idavoll.Catalogue

  # Bead idavoll-2be.22: the owner confirms the share of what they saw, not of a later edit.
  setup do
    admin = admin_fixture()
    team = team_fixture(admin)
    owner = user_fixture()
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, owner.email)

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

    {:ok, pending} =
      Catalogue.request_action(mcp, asset, :share_with_teams, %{"team_ids" => [team.id]})

    %{owner: owner, asset: asset, pending: pending, team: team}
  end

  defp fresh(owner, asset) do
    {:ok, asset} = Catalogue.get_asset(scope_for(owner), asset.id)
    asset
  end

  test "the request records the revision and a digest of what was asked about", %{
    asset: asset,
    owner: owner,
    pending: pending
  } do
    assert pending.revision_number == 1
    assert pending.asset_digest == Catalogue.asset_digest(fresh(owner, asset))
    refute Catalogue.stale_request?(pending, fresh(owner, asset))
  end

  test "an unchanged asset is shared on confirm", %{owner: owner, asset: asset, pending: pending} do
    assert {:ok, _} = Catalogue.confirm_pending(scope_for(owner), pending.id)
    assert fresh(owner, asset).visibility == :teams
  end

  test "new content after the request stops the share", %{
    owner: owner,
    asset: asset,
    pending: pending
  } do
    {:ok, _} =
      Catalogue.replace_content(scope_for(owner), fresh(owner, asset), "print('changed')")

    assert {:error, :content_changed} = Catalogue.confirm_pending(scope_for(owner), pending.id)
    assert fresh(owner, asset).visibility == :private

    # The request stays open, so the owner can still decline it.
    assert {:ok, [%{id: id}]} = Catalogue.list_pending(scope_for(owner), fresh(owner, asset))
    assert id == pending.id
    assert {:ok, _} = Catalogue.decline_pending(scope_for(owner), pending.id)
  end

  test "a changed description also stops the share", %{
    owner: owner,
    asset: asset,
    pending: pending
  } do
    {:ok, _} =
      Catalogue.update_asset(scope_for(owner), fresh(owner, asset), %{
        summary: "Now also sends emails"
      })

    assert {:error, :content_changed} = Catalogue.confirm_pending(scope_for(owner), pending.id)
  end

  test "retiring is not affected by edits", %{owner: owner, asset: asset} do
    {:ok, retire} = Catalogue.request_action(Scope.for_user(owner, :mcp), asset, :retire, %{})
    {:ok, _} = Catalogue.replace_content(scope_for(owner), fresh(owner, asset), "print('v2')")
    assert {:ok, _} = Catalogue.confirm_pending(scope_for(owner), retire.id)
  end

  test "a request made before digests existed cannot be confirmed, only declined", %{
    owner: owner,
    pending: pending
  } do
    Idavoll.Repo.query!("UPDATE pending_actions SET asset_digest = NULL WHERE id = $1", [
      Ecto.UUID.dump!(pending.id)
    ])

    assert {:error, :content_changed} = Catalogue.confirm_pending(scope_for(owner), pending.id)
    assert {:ok, _} = Catalogue.decline_pending(scope_for(owner), pending.id)
  end

  test "the page warns and offers only Decline after a change", %{
    conn: conn,
    owner: owner,
    asset: asset,
    pending: pending
  } do
    {:ok, view, _} = conn |> log_in_user(owner) |> live(~p"/assets/#{asset.id}")
    assert has_element?(view, "#confirm-#{pending.id}")
    refute has_element?(view, "#stale-#{pending.id}")

    {:ok, _} =
      Catalogue.replace_content(scope_for(owner), fresh(owner, asset), "print('changed')")

    {:ok, view, _} = build_conn() |> log_in_user(owner) |> live(~p"/assets/#{asset.id}")
    assert has_element?(view, "#stale-#{pending.id}", "revision 1")
    refute has_element?(view, "#confirm-#{pending.id}")
    assert has_element?(view, "#decline-#{pending.id}")
  end

  test "a confirm sent from a page opened before the change shares nothing", %{
    conn: conn,
    owner: owner,
    asset: asset,
    pending: pending
  } do
    {:ok, view, _} = conn |> log_in_user(owner) |> live(~p"/assets/#{asset.id}")

    {:ok, _} =
      Catalogue.replace_content(scope_for(owner), fresh(owner, asset), "print('changed')")

    view |> element("#confirm-#{pending.id}") |> render_click()
    assert render(view) =~ "nothing was shared"
    assert fresh(owner, asset).visibility == :private
  end
end
