defmodule Idavoll.UsageTest do
  use Idavoll.DataCase, async: false

  import Idavoll.AccountsFixtures

  alias Idavoll.{Catalogue, Usage}
  alias Idavoll.Usage.DailyCount

  setup do
    owner = user_fixture()
    other = user_fixture()
    team = team_fixture()
    {:ok, _} = Idavoll.Accounts.add_member(scope_for(admin_fixture()), team.id, owner.email)
    {:ok, _} = Idavoll.Accounts.add_member(scope_for(admin_fixture()), team.id, other.email)

    {:ok, asset} =
      Catalogue.register_asset(scope_for(owner), %{
        title: "Weekly report",
        summary: "Builds the Monday numbers",
        asset_type: :web_app,
        registered_via: :web_form,
        source_kind: :none
      })

    {:ok, asset} = Catalogue.share(scope_for(owner), asset, [team.id])
    %{owner: owner, other: other, asset: asset, scope: scope_for(other)}
  end

  test "counts an event for someone who is not the owner", %{asset: asset, scope: scope} do
    assert :ok = Usage.record(scope, asset, :open)
    assert :ok = Usage.record(scope, asset, :view)

    assert %{open: 1, view: 1, copy: 0, download: 0, mcp: 0} = Usage.totals([asset.id])[asset.id]
  end

  test "the owner's own visits are not counted", %{asset: asset, owner: owner} do
    for kind <- Usage.kinds(), do: assert(:ok = Usage.record(scope_for(owner), asset, kind))
    assert Repo.aggregate(DailyCount, :count) == 0
  end

  test "no signed-in person means nothing is counted", %{asset: asset} do
    assert :ok = Usage.record(Idavoll.Accounts.Scope.for_user(nil, :web, "x"), asset, :open)
    assert Repo.aggregate(DailyCount, :count) == 0
  end

  test "one person adds at most three counts a minute for one asset and kind", %{
    asset: asset,
    scope: scope
  } do
    for _ <- 1..10, do: Usage.record(scope, asset, :open)
    assert Usage.totals([asset.id])[asset.id].open == 3

    # Another kind and another person have their own budget.
    Usage.record(scope, asset, :copy)
    Usage.record(scope_for(user_fixture()), asset, :open)
    totals = Usage.totals([asset.id])[asset.id]
    assert totals.copy == 1
    assert totals.open == 4
  end

  test "only the last 30 days are totalled", %{asset: asset, scope: scope} do
    Usage.record(scope, asset, :open)

    Repo.insert_all(DailyCount, [
      %{asset_id: asset.id, day: Date.add(Date.utc_today(), -29), kind: :open, count: 5},
      %{asset_id: asset.id, day: Date.add(Date.utc_today(), -30), kind: :open, count: 100}
    ])

    assert Usage.totals([asset.id])[asset.id].open == 6
    assert Usage.totals([asset.id], 60)[asset.id].open == 106
  end

  test "taken counts opens, copies, downloads and reads, not views", %{asset: asset} do
    Repo.insert_all(DailyCount, [
      %{asset_id: asset.id, day: Date.utc_today(), kind: :view, count: 50},
      %{asset_id: asset.id, day: Date.utc_today(), kind: :open, count: 1},
      %{asset_id: asset.id, day: Date.utc_today(), kind: :copy, count: 2},
      %{asset_id: asset.id, day: Date.utc_today(), kind: :download, count: 3},
      %{asset_id: asset.id, day: Date.utc_today(), kind: :mcp, count: 4}
    ])

    assert Usage.taken([asset.id]) == %{asset.id => 10}
  end

  test "an asset without events has zero everywhere", %{asset: asset} do
    assert Usage.totals([asset.id])[asset.id] == %{view: 0, open: 0, copy: 0, download: 0, mcp: 0}
    assert Usage.taken([asset.id]) == %{asset.id => 0}
  end

  test "the table holds counts only, no person", %{asset: asset, scope: scope} do
    Usage.record(scope, asset, :open)

    %{rows: rows} =
      Repo.query!(
        "SELECT column_name FROM information_schema.columns WHERE table_name = 'asset_usage_daily' ORDER BY 1"
      )

    assert List.flatten(rows) == ["asset_id", "count", "day", "kind"]
  end

  test "the database refuses an unknown kind or a negative count", %{asset: asset} do
    id = Ecto.UUID.dump!(asset.id)

    for {kind, count, constraint} <- [
          {"stare", 1, "kind_must_be_known"},
          {"open", -1, "count_must_not_be_negative"}
        ] do
      error =
        assert_raise Postgrex.Error, fn ->
          Repo.query!(
            "INSERT INTO asset_usage_daily (asset_id, day, kind, count) VALUES ($1, CURRENT_DATE, $2, $3)",
            [id, kind, count]
          )
        end

      assert error.postgres.constraint == constraint
    end
  end

  test "deleting an asset removes its counters", %{asset: asset, scope: scope} do
    Usage.record(scope, asset, :open)
    assert Repo.aggregate(DailyCount, :count) == 1
    Repo.query!("DELETE FROM assets WHERE id = $1", [Ecto.UUID.dump!(asset.id)])
    assert Repo.aggregate(DailyCount, :count) == 0
  end
end
