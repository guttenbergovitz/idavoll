defmodule Idavoll.Repo.Migrations.AddArtifacts do
  @moduledoc """
  Updates resources based on their most recent snapshots.

  Uploaded files (spec 0010, section 3): bytes in PostgreSQL, one per revision, append-only
  like revisions (the audited redaction of spec 0007 may rewrite text files), with size and
  hash enforced by the database. Revision content is empty for uploaded files.
  """

  use Ecto.Migration

  def up do
    create table(:asset_artifacts, primary_key: false) do
      add :id, :uuid, null: false, default: fragment("uuid_generate_v7()"), primary_key: true
      add :filename, :text, null: false
      add :media_type, :text, null: false
      add :size_bytes, :bigint, null: false
      add :sha256, :binary, null: false
      add :data, :binary, null: false

      add :inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :revision_id,
          references(:asset_revisions,
            column: :id,
            name: "asset_artifacts_revision_id_fkey",
            type: :uuid,
            prefix: "public",
            on_delete: :delete_all
          ),
          null: false
    end

    create unique_index(:asset_artifacts, [:revision_id],
             name: "asset_artifacts_one_per_revision_index"
           )

    alter table(:asset_artifacts) do
      add :asset_id,
          references(:assets,
            column: :id,
            name: "asset_artifacts_asset_id_fkey",
            type: :uuid,
            prefix: "public",
            on_delete: :delete_all
          ),
          null: false
    end

    alter table(:asset_revisions) do
      modify :content, :text, null: true
    end

    create constraint(:asset_artifacts, :size_between_1_byte_and_5_mb,
             check: "size_bytes >= 1 AND size_bytes <= 5242880"
           )

    create constraint(:asset_artifacts, :size_matches_data,
             check: "octet_length(data) = size_bytes"
           )

    create constraint(:asset_artifacts, :sha256_is_32_bytes, check: "octet_length(sha256) = 32")

    create index(:asset_artifacts, [:asset_id])

    execute """
    CREATE TRIGGER asset_artifacts_append_only
    BEFORE UPDATE OR DELETE ON asset_artifacts
    FOR EACH ROW EXECUTE FUNCTION idavoll_reject_history_change();
    """
  end

  def down do
    execute "DROP TRIGGER IF EXISTS asset_artifacts_append_only ON asset_artifacts"

    drop index(:asset_artifacts, [:asset_id])
    drop constraint(:asset_artifacts, :sha256_is_32_bytes)
    drop constraint(:asset_artifacts, :size_matches_data)
    drop constraint(:asset_artifacts, :size_between_1_byte_and_5_mb)

    alter table(:asset_revisions) do
      modify :content, :text, null: false
    end

    drop constraint(:asset_artifacts, "asset_artifacts_asset_id_fkey")

    drop constraint(:asset_artifacts, "asset_artifacts_revision_id_fkey")

    alter table(:asset_artifacts) do
      remove :asset_id
    end

    drop_if_exists unique_index(:asset_artifacts, [:revision_id],
                     name: "asset_artifacts_one_per_revision_index"
                   )

    drop table(:asset_artifacts)
  end
end
