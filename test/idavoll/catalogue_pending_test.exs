defmodule Idavoll.CataloguePendingTest do
  use Idavoll.DataCase, async: true

  import Ecto.Query, only: [from: 2]
  import Idavoll.AccountsFixtures

  alias Idavoll.{Accounts, Catalogue, Repo}
  alias Idavoll.Accounts.Scope

  # Spec 0005, section 3: assistants ask, owners confirm in a browser.

  setup do
    admin = admin_fixture()
    team = team_fixture(admin, "Finance")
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

    %{owner: owner, team: team, asset: asset, mcp: Scope.for_user(owner, :mcp)}
  end

  defp share_request(%{mcp: mcp, asset: asset, team: team}) do
    {:ok, pending} =
      Catalogue.request_action(mcp, asset, :share_with_teams, %{"team_ids" => [team.id]})

    pending
  end

  test "a request changes nothing; confirming runs it as the owner on the web channel", ctx do
    pending = share_request(ctx)
    {:ok, asset} = Catalogue.get_asset(scope_for(ctx.owner), ctx.asset.id)
    assert asset.visibility == :private
    assert {:ok, [%{id: id}]} = Catalogue.list_pending(scope_for(ctx.owner), asset)
    assert id == pending.id

    assert {:ok, %{status: :confirmed}} = Catalogue.confirm_pending(scope_for(ctx.owner), id)
    {:ok, asset} = Catalogue.get_asset(scope_for(ctx.owner), ctx.asset.id)
    assert asset.visibility == :teams
    assert {:ok, []} = Catalogue.list_pending(scope_for(ctx.owner), asset)

    assert [%{channel: "web", details: details}] =
             Repo.all(
               from v in "assets_versions",
                 where:
                   v.version_source_id == type(^asset.id, :binary_id) and
                     v.version_action_name == "share_with_teams",
                 select: %{channel: v.channel, details: v.details}
             )

    assert details["pending_action_id"] == id
  end

  test "a request is used once, and declined or expired requests cannot be confirmed", ctx do
    scope = scope_for(ctx.owner)
    used = share_request(ctx)
    assert {:ok, _} = Catalogue.confirm_pending(scope, used.id)
    assert {:error, :not_found} = Catalogue.confirm_pending(scope, used.id)

    declined = share_request(ctx)
    assert {:ok, %{status: :declined}} = Catalogue.decline_pending(scope, declined.id)
    assert {:error, :not_found} = Catalogue.confirm_pending(scope, declined.id)

    {:ok, retire} = Catalogue.request_action(ctx.mcp, ctx.asset, :retire, %{})
    Repo.query!("UPDATE pending_actions SET expires_at = now() - interval '1 second'")
    assert {:error, :not_found} = Catalogue.confirm_pending(scope, retire.id)
    assert {:ok, %{lifecycle: :experimental}} = Catalogue.get_asset(scope, ctx.asset.id)
  end

  test "only the owner, in a browser session, can see or confirm a request", ctx do
    pending = share_request(ctx)
    stranger = user_fixture()

    assert {:error, :not_found} = Catalogue.confirm_pending(ctx.mcp, pending.id)
    assert {:error, :not_found} = Catalogue.confirm_pending(scope_for(stranger), pending.id)
    assert {:error, :not_found} = Catalogue.decline_pending(scope_for(stranger), pending.id)
    assert {:ok, []} = Catalogue.list_pending(scope_for(stranger), ctx.asset)

    assert {:error, _} =
             Catalogue.request_action(Scope.for_user(stranger, :mcp), ctx.asset, :retire, %{})

    assert {:ok, %{status: :confirmed}} =
             Catalogue.confirm_pending(scope_for(ctx.owner), pending.id)
  end
end
