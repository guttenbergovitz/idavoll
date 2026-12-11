defmodule Idavoll.Usage do
  @moduledoc """
  First-party usage counters (spec 0013, asset access model section 3.4). Idavoll counts what it
  can see itself: an asset page viewed, a link opened, text copied, a file downloaded, an asset
  read by an assistant over MCP. Plain Ecto, no Ash (the stop line of ADR 0006).

  Only counts are kept, per asset, kind and day. No person is stored, so the counters hold no
  personal data and cannot answer who used what. An "open" is a click inside Idavoll. It does not
  mean the thing was used successfully, and the interface says "opens", not "users".

  Callers record only after the asset was read through its normal policy. The owner's own
  visits are not counted. One person adds at most a few counts per minute for one asset and
  kind, so refreshing a page does not inflate a number.

  ponytail: no retention job yet. Ceiling: one small row per asset, kind and day. Upgrade path:
  delete rows older than a chosen age when the first job runner exists.
  """
  import Ecto.Query

  require Logger

  alias Idavoll.Accounts.Scope
  alias Idavoll.Catalogue.Asset
  alias Idavoll.RateLimiter
  alias Idavoll.Repo
  alias Idavoll.Usage.DailyCount

  @kinds [:view, :open, :copy, :download, :mcp]
  # What counts as taking something: not a page view, which most people only glance at.
  @taking [:open, :copy, :download, :mcp]
  @per_minute 3
  @default_days 30

  def kinds, do: @kinds
  def taking_kinds, do: @taking
  def default_days, do: @default_days

  @doc "Counts one event. Always returns `:ok`; a failure to count never breaks the request."
  @spec record(Scope.t(), Asset.t(), atom()) :: :ok
  def record(%Scope{user: %{id: user_id}}, %Asset{id: asset_id, owner_id: owner_id}, kind)
      when kind in @kinds and user_id != owner_id do
    case RateLimiter.hit({:usage, user_id, asset_id, kind}, @per_minute) do
      :ok -> increment(asset_id, kind)
      {:error, :rate_limited} -> :ok
    end
  end

  def record(_scope, _asset, _kind), do: :ok

  defp increment(asset_id, kind) do
    Repo.insert_all(
      DailyCount,
      [%{asset_id: asset_id, day: Date.utc_today(), kind: kind, count: 1}],
      on_conflict: [inc: [count: 1]],
      conflict_target: [:asset_id, :day, :kind]
    )

    :ok
  rescue
    error in [Postgrex.Error, DBConnection.ConnectionError] ->
      Logger.warning("usage count failed: #{inspect(error.__struct__)}")
      :ok
  end

  @doc """
  Counts per kind for each of `asset_ids` over the last `days` days:
  `%{asset_id => %{view: 3, open: 1, ...}}`. Kinds without events are 0.
  """
  def totals(asset_ids, days \\ @default_days) when is_list(asset_ids) do
    since = Date.add(Date.utc_today(), -(days - 1))

    rows =
      Repo.all(
        from c in DailyCount,
          where: c.asset_id in ^asset_ids and c.day >= ^since,
          group_by: [c.asset_id, c.kind],
          select: {c.asset_id, c.kind, sum(c.count)}
      )

    empty = Map.new(@kinds, &{&1, 0})

    Enum.reduce(rows, Map.new(asset_ids, &{&1, empty}), fn {asset_id, kind, total}, acc ->
      Map.update!(acc, asset_id, &Map.put(&1, kind, Decimal.to_integer(total)))
    end)
  end

  @doc "Opens, copies, downloads and assistant reads over the last `days` days, per asset."
  def taken(asset_ids, days \\ @default_days) do
    asset_ids
    |> totals(days)
    |> Map.new(fn {id, counts} ->
      {id, counts |> Map.take(@taking) |> Map.values() |> Enum.sum()}
    end)
  end
end
