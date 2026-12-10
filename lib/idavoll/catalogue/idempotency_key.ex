defmodule Idavoll.Catalogue.IdempotencyKey do
  @moduledoc """
  Client-supplied key that makes `register` safe to retry (ADR 0004, I11). Internal technical
  table, so plain Ecto rather than an Ash governance resource.
  """
  use Ecto.Schema

  @primary_key {:id, Ecto.UUID, autogenerate: [version: 7]}
  @foreign_key_type Ecto.UUID

  schema "idempotency_keys" do
    field :user_id, Ecto.UUID
    field :key, :string
    field :request_hash, :binary
    field :asset_id, Ecto.UUID
    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @doc "Stable hash of the registration payload, independent of map ordering."
  def request_hash(params), do: :crypto.hash(:sha256, :erlang.term_to_binary(normalise(params)))

  defp normalise(map) when is_map(map),
    do: map |> Enum.map(fn {k, v} -> {to_string(k), normalise(v)} end) |> Enum.sort()

  defp normalise(list) when is_list(list), do: Enum.map(list, &normalise/1)
  defp normalise(value), do: value
end
