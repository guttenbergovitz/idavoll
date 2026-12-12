defmodule Idavoll.Repo.Migrations.AddGovernanceRevocationsAndReads do
  @moduledoc """
  Early revocation of governance grants and a log of actual content reads (bead idavoll-2be.26).
  Both tables are append-only, like the grants themselves. Generated, then given the triggers,
  a check on the read kind and an index for listing reads per grant.
  """

  use Ecto.Migration

  def up do
    create table(:governance_access_revocations, primary_key: false) do
      add :id, :uuid, null: false, default: fragment("uuid_generate_v7()"), primary_key: true
      add :revoked_by_id, :uuid, null: false
      add :channel, :text, null: false

      add :inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :access_id,
          references(:governance_accesses,
            column: :id,
            name: "governance_access_revocations_access_id_fkey",
            type: :uuid,
            prefix: "public",
            on_delete: :restrict
          ),
          null: false
    end

    create unique_index(:governance_access_revocations, [:access_id],
             name: "governance_access_revocations_once_per_access_index"
           )

    create table(:governance_content_reads, primary_key: false) do
      add :id, :uuid, null: false, default: fragment("uuid_generate_v7()"), primary_key: true
      add :admin_id, :uuid, null: false
      add :kind, :text, null: false

      add :inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :access_id,
          references(:governance_accesses,
            column: :id,
            name: "governance_content_reads_access_id_fkey",
            type: :uuid,
            prefix: "public",
            on_delete: :restrict
          ),
          null: false
    end

    create constraint(:governance_content_reads, :kind_must_be_known,
             check: "kind IN ('view', 'download')"
           )

    create index(:governance_content_reads, [:access_id])

    for table <- ~w(governance_access_revocations governance_content_reads) do
      execute """
      CREATE TRIGGER #{table}_append_only
      BEFORE UPDATE OR DELETE ON #{table}
      FOR EACH ROW EXECUTE FUNCTION idavoll_reject_history_change();
      """
    end
  end

  def down do
    for table <- ~w(governance_access_revocations governance_content_reads) do
      execute "DROP TRIGGER IF EXISTS #{table}_append_only ON #{table}"
    end

    drop constraint(:governance_content_reads, "governance_content_reads_access_id_fkey")

    drop table(:governance_content_reads)

    drop constraint(
           :governance_access_revocations,
           "governance_access_revocations_access_id_fkey"
         )

    drop_if_exists unique_index(:governance_access_revocations, [:access_id],
                     name: "governance_access_revocations_once_per_access_index"
                   )

    drop table(:governance_access_revocations)
  end
end
