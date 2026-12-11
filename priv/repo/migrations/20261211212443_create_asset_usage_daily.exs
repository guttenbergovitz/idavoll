defmodule Idavoll.Repo.Migrations.CreateAssetUsageDaily do
  @moduledoc """
  Usage counters (spec 0013): how often an asset was viewed, opened, copied, downloaded or read
  by an assistant, per day. Counts only. No person is recorded, so there is no personal data and
  nothing to look up about who used what.
  """
  use Ecto.Migration

  def change do
    create table(:asset_usage_daily, primary_key: false) do
      add :asset_id, references(:assets, type: :uuid, on_delete: :delete_all),
        null: false,
        primary_key: true

      add :day, :date, null: false, primary_key: true
      add :kind, :text, null: false, primary_key: true
      add :count, :bigint, null: false, default: 0
    end

    create constraint(:asset_usage_daily, :kind_must_be_known,
             check: "kind IN ('view', 'open', 'copy', 'download', 'mcp')"
           )

    create constraint(:asset_usage_daily, :count_must_not_be_negative, check: "count >= 0")
    create index(:asset_usage_daily, [:day])
  end
end
