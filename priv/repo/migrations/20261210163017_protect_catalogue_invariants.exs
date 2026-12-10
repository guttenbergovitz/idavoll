defmodule Idavoll.Repo.Migrations.ProtectCatalogueInvariants do
  @moduledoc """
  Catalogue invariants enforced by the database (domain model, section 5):
  I1 owner exists, I6 append-only history, I7 immutable revisions, I8 content size,
  I9 http(s) URLs only, I11 idempotency keys.
  """
  use Ecto.Migration

  def up do
    alter table(:assets) do
      modify :owner_id, references(:users, type: :uuid, on_delete: :restrict), null: false
    end

    alter table(:asset_revisions) do
      modify :created_by_id, references(:users, type: :uuid, on_delete: :restrict), null: false
    end

    create index(:assets, [:owner_id])

    create constraint(:assets, :external_url_must_be_http,
             check: "external_url IS NULL OR external_url ~* '^https?://'"
           )

    create constraint(:access_methods, :url_must_be_http,
             check: "url IS NULL OR url ~* '^https?://'"
           )

    create constraint(:asset_revisions, :content_at_most_64_kib,
             check: "octet_length(content) <= 65536"
           )

    create constraint(:assets, :source_matches_url,
             check: "source_kind <> 'external_url' OR external_url IS NOT NULL"
           )

    # Same function as the team history (migration ProtectTeamHistoryAndLinkUsers).
    for table <- ~w(assets_versions asset_revisions) do
      execute """
      CREATE TRIGGER #{table}_append_only
      BEFORE UPDATE OR DELETE ON #{table}
      FOR EACH ROW EXECUTE FUNCTION idavoll_reject_history_change();
      """
    end

    create table(:idempotency_keys, primary_key: false) do
      add :id, :uuid, primary_key: true
      add :user_id, references(:users, type: :uuid, on_delete: :delete_all), null: false
      add :key, :string, null: false
      add :request_hash, :binary, null: false
      add :asset_id, references(:assets, type: :uuid, on_delete: :delete_all), null: false
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:idempotency_keys, [:user_id, :key])
  end

  def down do
    drop table(:idempotency_keys)

    for table <- ~w(assets_versions asset_revisions) do
      execute "DROP TRIGGER IF EXISTS #{table}_append_only ON #{table}"
    end

    drop constraint(:assets, :source_matches_url)
    drop constraint(:asset_revisions, :content_at_most_64_kib)
    drop constraint(:access_methods, :url_must_be_http)
    drop constraint(:assets, :external_url_must_be_http)
    drop index(:assets, [:owner_id])
    drop constraint(:asset_revisions, "asset_revisions_created_by_id_fkey")
    drop constraint(:assets, "assets_owner_id_fkey")
  end
end
