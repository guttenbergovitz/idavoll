defmodule Idavoll.RateLimiter do
  @moduledoc """
  Fixed-window request counter in ETS (threat model TM-D3, test S10). No new infrastructure.

  ponytail: per node and per minute window. Ceiling: limits multiply with nodes, and a burst at a
  window edge can reach twice the limit. Upgrade path: a sliding window or a shared store when
  Idavoll runs on more than one node.
  """
  use GenServer

  @table __MODULE__
  @window_ms 60_000

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "Counts one hit for `key`; returns `:ok` while within `limit` per minute, else `{:error, :rate_limited}`."
  def hit(key, limit) do
    window = div(System.system_time(:millisecond), @window_ms)

    case :ets.update_counter(@table, {key, window}, {2, 1}, {{key, window}, 0}) do
      count when count <= limit -> :ok
      _ -> {:error, :rate_limited}
    end
  end

  @doc "Like `hit/2` but does not count: `:ok` while `key` is still under `limit` this minute."
  def check(key, limit) do
    window = div(System.system_time(:millisecond), @window_ms)

    case :ets.lookup(@table, {key, window}) do
      [{_, count}] when count >= limit -> {:error, :rate_limited}
      _ -> :ok
    end
  end

  @impl true
  def init(nil) do
    :ets.new(@table, [:named_table, :public, :set, write_concurrency: true])
    schedule_sweep()
    {:ok, nil}
  end

  @impl true
  def handle_info(:sweep, state) do
    current = div(System.system_time(:millisecond), @window_ms)
    :ets.select_delete(@table, [{{{:_, :"$1"}, :_}, [{:<, :"$1", current}], [true]}])
    schedule_sweep()
    {:noreply, state}
  end

  defp schedule_sweep, do: Process.send_after(self(), :sweep, @window_ms)
end
