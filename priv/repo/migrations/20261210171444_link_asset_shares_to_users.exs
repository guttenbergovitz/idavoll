defmodule Idavoll.Repo.Migrations.LinkAssetSharesToUsers do
  use Ecto.Migration

  def change do
    alter table(:asset_shares) do
      modify :shared_by_id, references(:users, type: :uuid, on_delete: :restrict),
        null: false,
        from: {:uuid, null: false}
    end

    create index(:asset_shares, [:team_id])
  end
end
