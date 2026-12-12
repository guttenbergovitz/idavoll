defmodule Idavoll.Repo.Migrations.LimitArtifactInsertSize do
  @moduledoc """
  The table allows files up to 16 MB, because redaction may lengthen a text file. A new file may
  only be 5 MB, and until now only the application checked that. This trigger checks it in the
  database for inserts; updates (redaction) keep the 16 MB ceiling (bead idavoll-96p).
  """
  use Ecto.Migration

  def up do
    execute """
    CREATE FUNCTION idavoll_limit_artifact_insert() RETURNS trigger AS $$
    BEGIN
      IF octet_length(NEW.data) > 5 * 1024 * 1024 THEN
        RAISE EXCEPTION 'a new file may be at most 5 MB' USING ERRCODE = 'check_violation';
      END IF;
      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql
    """

    execute """
    CREATE TRIGGER asset_artifacts_insert_limit
    BEFORE INSERT ON asset_artifacts
    FOR EACH ROW EXECUTE FUNCTION idavoll_limit_artifact_insert()
    """
  end

  def down do
    execute "DROP TRIGGER IF EXISTS asset_artifacts_insert_limit ON asset_artifacts"
    execute "DROP FUNCTION IF EXISTS idavoll_limit_artifact_insert()"
  end
end
