defmodule Idavoll.Accounts.OidcCache do
  @moduledoc """
  Short-lived cache for the identity provider's discovery document and signing keys, so an
  anonymous sign-in request does not cause outbound calls every time (security review 0001, F2).
  Only successful results are stored. Entries live in ETS and expire by time.

  ponytail: per node, no size cap (one entry per issuer and JWKS address, so it stays tiny).
  Upgrade path: a shared cache if Idavoll runs on several nodes.
  """
  use GenServer

  @table __MODULE__

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "Returns the cached value for `key`, or runs `fun` and caches an `{:ok, value}` for `ttl_ms`."
  def fetch(key, ttl_ms, fun) do
    now = now()

    case :ets.lookup(@table, key) do
      [{_, value, _stored_at, expires}] when expires > now ->
        {:ok, value}

      _ ->
        with {:ok, value} <- fun.() do
          :ets.insert(@table, {key, value, now, now + ttl_ms})
          {:ok, value}
        end
    end
  end

  @doc "Milliseconds since `key` was stored, or nil."
  def age(key) do
    case :ets.lookup(@table, key) do
      [{_, _value, stored_at, _expires}] -> now() - stored_at
      _ -> nil
    end
  end

  def delete(key), do: :ets.delete(@table, key)
  def clear, do: :ets.delete_all_objects(@table)

  @impl true
  def init(nil) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    {:ok, nil}
  end

  defp now, do: System.monotonic_time(:millisecond)
end
