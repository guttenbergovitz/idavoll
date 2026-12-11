defmodule Idavoll.Usage.DailyCount do
  @moduledoc "One counter row: how often `kind` happened to an asset on one day (spec 0013)."
  use Ecto.Schema

  @primary_key false
  @foreign_key_type Ecto.UUID

  schema "asset_usage_daily" do
    belongs_to :asset, Idavoll.Catalogue.Asset, primary_key: true
    field :day, :date, primary_key: true
    field :kind, Ecto.Enum, values: [:view, :open, :copy, :download, :mcp], primary_key: true
    field :count, :integer
  end
end
