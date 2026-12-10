defmodule Idavoll.Repo.Migrations.ProtectAccessTokens do
  use Ecto.Migration

  def up do
    alter table(:access_tokens) do
      modify :user_id, references(:users, type: :uuid, on_delete: :delete_all), null: false
    end

    create index(:access_tokens, [:user_id])

    create constraint(:access_tokens, :scopes_must_be_known,
             check:
               "scopes <@ ARRAY['read', 'write', 'manage']::text[] AND cardinality(scopes) > 0"
           )

    execute """
    CREATE TRIGGER access_tokens_versions_append_only
    BEFORE UPDATE OR DELETE ON access_tokens_versions
    FOR EACH ROW EXECUTE FUNCTION idavoll_reject_history_change();
    """
  end

  def down do
    execute "DROP TRIGGER IF EXISTS access_tokens_versions_append_only ON access_tokens_versions"
    drop constraint(:access_tokens, :scopes_must_be_known)
    drop index(:access_tokens, [:user_id])
    drop constraint(:access_tokens, "access_tokens_user_id_fkey")
  end
end
