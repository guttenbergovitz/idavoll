defmodule Idavoll.CatalogueSharingTest do
  use Idavoll.DataCase, async: true

  import Idavoll.AccountsFixtures

  alias Idavoll.{Accounts, Catalogue}

  # Spec 0003.

  setup do
    admin = admin_fixture()
    team = team_fixture(admin, "Finance")
    other_team = team_fixture(admin, "Legal")
    a = user_fixture(display_name: "Ada")
    b = user_fixture(display_name: "Ben")
    c = user_fixture(display_name: "Cleo")
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, a.email)
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, b.email)
    {:ok, _} = Accounts.add_member(scope_for(admin), other_team.id, c.email)
    %{team: team, other_team: other_team, a: a, b: b, c: c, admin: admin}
  end

  defp snippet(user, extra \\ %{}) do
    {:ok, asset} =
      Catalogue.register_asset(
        scope_for(user),
        Map.merge(
          %{
            title: "Receipt checker script",
            summary: "Checks receipts against the travel policy",
            asset_type: :script,
            registered_via: :snippet,
            source_kind: :inline_text,
            content: "print('ok')",
            access_methods: [%{kind: :copy_content, label: "Copy"}]
          },
          extra
        )
      )

    asset
  end

  test "end to end: A shares, B in the team finds and opens it, C outside cannot (criterion 5)",
       ctx do
    asset = snippet(ctx.a)
    assert {:ok, %{visibility: :teams}} = Catalogue.share(scope_for(ctx.a), asset, [ctx.team.id])

    assert {:ok, [found]} = Catalogue.search_marketplace(scope_for(ctx.b), %{query: "receipt"})
    assert found.id == asset.id
    assert [%{kind: :copy_content}] = found.access_methods

    assert {:ok, opened} = Catalogue.get_asset(scope_for(ctx.b), asset.id)
    assert [%{content: "print('ok')"}] = opened.revisions

    assert {:ok, []} = Catalogue.search_marketplace(scope_for(ctx.c), %{query: "receipt"})
    assert {:error, :not_found} = Catalogue.get_asset(scope_for(ctx.c), asset.id)
  end

  test "private assets and retired assets never appear in the marketplace", ctx do
    _private = snippet(ctx.a, %{title: "Private receipt thing"})
    shared = snippet(ctx.a)
    {:ok, shared} = Catalogue.share(scope_for(ctx.a), shared, [ctx.team.id])

    assert {:ok, [_]} = Catalogue.search_marketplace(scope_for(ctx.b), %{query: "receipt"})
    {:ok, _} = Catalogue.retire_asset(scope_for(ctx.a), shared)
    assert {:ok, []} = Catalogue.search_marketplace(scope_for(ctx.b), %{query: "receipt"})
  end

  test "search by words and type, and LIKE wildcards are literal", ctx do
    s = snippet(ctx.a)
    {:ok, _} = Catalogue.share(scope_for(ctx.a), s, [ctx.team.id])

    app =
      snippet(ctx.a, %{
        title: "Travel expense app",
        summary: "Submit expenses",
        asset_type: :web_app,
        registered_via: :external_reference,
        source_kind: :external_url,
        external_url: "https://expenses.example.com",
        content: nil,
        access_methods: [%{kind: :open_link, url: "https://expenses.example.com"}]
      })

    {:ok, _} = Catalogue.share(scope_for(ctx.a), app, [ctx.team.id])
    scope = scope_for(ctx.b)

    assert {:ok, [_, _]} = Catalogue.search_marketplace(scope, %{query: "travel"})

    assert {:ok, [%{asset_type: :web_app}]} =
             Catalogue.search_marketplace(scope, %{query: "travel", asset_type: :web_app})

    assert {:ok, [%{title: "Receipt checker script"}]} =
             Catalogue.search_marketplace(scope, %{query: "receipt policy"})

    assert {:ok, []} = Catalogue.search_marketplace(scope, %{query: "%"})
  end

  test "only the owner shares, and only with their own teams", ctx do
    asset = snippet(ctx.a)

    assert {:error, %Ash.Error.Forbidden{}} =
             Catalogue.share(scope_for(ctx.b), asset, [ctx.team.id])

    # Refused by the team check before the policy runs; either way nothing is shared.
    assert {:error, _} = Catalogue.share(scope_for(ctx.admin), asset, [ctx.team.id])

    assert {:error, %Ash.Error.Invalid{}} =
             Catalogue.share(scope_for(ctx.a), asset, [ctx.other_team.id])

    assert {:error, %Ash.Error.Invalid{}} = Catalogue.share(scope_for(ctx.a), asset, [])

    assert {:ok, %{visibility: :private, shares: []}} =
             Catalogue.get_asset(scope_for(ctx.a), asset.id)
  end

  test "making it private removes access again; each change writes one history row with the teams",
       ctx do
    asset = snippet(ctx.a)
    {:ok, asset} = Catalogue.share(scope_for(ctx.a), asset, [ctx.team.id])
    assert {:ok, _} = Catalogue.get_asset(scope_for(ctx.b), asset.id)

    {:ok, asset} = Catalogue.make_private(scope_for(ctx.a), asset)
    assert asset.visibility == :private
    assert {:error, :not_found} = Catalogue.get_asset(scope_for(ctx.b), asset.id)

    rows =
      Repo.all(
        from v in "assets_versions",
          where: v.version_source_id == type(^asset.id, :binary_id),
          order_by: v.version_inserted_at,
          select: {v.version_action_name, v.details}
      )

    team_id = ctx.team.id

    assert [
             {"register", _},
             {"share_with_teams", %{"team_ids" => [^team_id]}},
             {"make_private", %{"team_ids" => []}}
           ] = rows
  end

  test "duplicate hints include shared assets the user can see, never invisible ones (S3)", ctx do
    shared = snippet(ctx.a)
    {:ok, _} = Catalogue.share(scope_for(ctx.a), shared, [ctx.team.id])
    _private = snippet(ctx.a, %{title: "Receipt private draft"})

    assert [%{id: id}] = Catalogue.similar_assets(scope_for(ctx.b), "receipt scanner")
    assert id == shared.id
    assert Catalogue.similar_assets(scope_for(ctx.c), "receipt scanner") == []
  end

  test "a member who leaves the team loses access", ctx do
    asset = snippet(ctx.a)
    {:ok, _} = Catalogue.share(scope_for(ctx.a), asset, [ctx.team.id])
    {:ok, team} = Accounts.get_team(scope_for(ctx.admin), ctx.team.id)
    membership = Enum.find(team.memberships, &(&1.user_id == ctx.b.id))
    :ok = Accounts.remove_member(scope_for(ctx.admin), membership)

    assert {:error, :not_found} = Catalogue.get_asset(scope_for(ctx.b), asset.id)
  end

  test "retiring removes access for team members, not for the owner (spec 0005, I3)", ctx do
    asset = snippet(ctx.a)
    {:ok, asset} = Catalogue.share(scope_for(ctx.a), asset, [ctx.team.id])
    assert {:ok, _} = Catalogue.get_asset(scope_for(ctx.b), asset.id)

    {:ok, _} = Catalogue.retire_asset(scope_for(ctx.a), asset)

    assert {:error, :not_found} = Catalogue.get_asset(scope_for(ctx.b), asset.id)
    assert {:ok, %{lifecycle: :retired}} = Catalogue.get_asset(scope_for(ctx.a), asset.id)
  end
end
