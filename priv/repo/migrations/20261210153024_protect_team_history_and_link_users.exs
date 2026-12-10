defmodule Idavoll.Repo.Migrations.ProtectTeamHistoryAndLinkUsers do
  @moduledoc """
  Database-level invariants Ash does not generate (domain model, section 5):

  * I6: version tables are append-only. The only escape is a transaction that sets
    `SET LOCAL idavoll.redaction = 'on'`, reserved for the audited `redact` operation.
  * Membership points at an existing user and has a known role.
  """
  use Ecto.Migration

  @version_tables ~w(teams_versions team_memberships_versions)

  def up do
    execute """
    CREATE OR REPLACE FUNCTION idavoll_reject_history_change() RETURNS trigger AS $$
    BEGIN
      IF current_setting('idavoll.redaction', true) = 'on' THEN
        RETURN COALESCE(NEW, OLD);
      END IF;
      RAISE EXCEPTION 'history in % is append-only', TG_TABLE_NAME
        USING ERRCODE = 'insufficient_privilege';
    END;
    $$ LANGUAGE plpgsql;
    """

    for table <- @version_tables do
      execute """
      CREATE TRIGGER #{table}_append_only
      BEFORE UPDATE OR DELETE ON #{table}
      FOR EACH ROW EXECUTE FUNCTION idavoll_reject_history_change();
      """
    end

    alter table(:team_memberships) do
      modify :user_id, references(:users, type: :uuid, on_delete: :delete_all), null: false
    end

    create constraint(:team_memberships, :role_must_be_known,
             check: "role IN ('member', 'maintainer')"
           )
  end

  def down do
    drop constraint(:team_memberships, :role_must_be_known)
    drop constraint(:team_memberships, "team_memberships_user_id_fkey")

    for table <- @version_tables do
      execute "DROP TRIGGER IF EXISTS #{table}_append_only ON #{table}"
    end

    execute "DROP FUNCTION IF EXISTS idavoll_reject_history_change()"
  end
end
