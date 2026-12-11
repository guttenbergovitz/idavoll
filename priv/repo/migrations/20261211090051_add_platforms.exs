defmodule Idavoll.Repo.Migrations.AddPlatforms do
  @moduledoc """
  Platforms (spec 0011, ADR 0012): the table, the built-in list, a required platform on every
  asset (existing assets go to `other`), a status check and append-only history. Generated, then
  hand-edited so the existing assets can be backfilled before the column becomes required.
  """

  use Ecto.Migration

  def up do
    alter table(:assets) do
      add :platform_id, :uuid
    end

    create table(:platforms, primary_key: false) do
      add :id, :uuid, null: false, default: fragment("uuid_generate_v7()"), primary_key: true
    end

    alter table(:platforms) do
      add :key, :text, null: false
      add :name, :text, null: false
      add :status, :text, null: false, default: "review"
      add :block_registration, :boolean, null: false, default: false
      add :builtin, :boolean, null: false, default: false
      add :retired_at, :utc_datetime_usec

      add :inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
    end

    create unique_index(:platforms, [:key], name: "platforms_unique_key_index")

    create unique_index(:platforms, [:name], name: "platforms_unique_name_index")

    create constraint(:platforms, :status_must_be_known,
             check: "status IN ('allowed', 'tolerated', 'review', 'prohibited')"
           )

    create table(:platforms_versions, primary_key: false) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :version_action_type, :text, null: false
      add :version_action_name, :text, null: false
      add :channel, :text
      add :request_id, :text
      add :details, :map
      add :version_source_id, :uuid, null: false
      add :changes, :map

      add :version_inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :version_updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :actor_id, :uuid
    end

    execute """
    CREATE TRIGGER platforms_versions_append_only
    BEFORE UPDATE OR DELETE ON platforms_versions
    FOR EACH ROW EXECUTE FUNCTION idavoll_reject_history_change();
    """

    # Built-ins are tolerated; `other` is the fallback and starts under review.
    execute """
    INSERT INTO platforms (key, name, status, builtin) VALUES
      ('claude', 'Claude', 'tolerated', true),
      ('chatgpt', 'ChatGPT', 'tolerated', true),
      ('gemini', 'Gemini', 'tolerated', true),
      ('microsoft-copilot', 'Microsoft Copilot', 'tolerated', true),
      ('bolt', 'Bolt', 'tolerated', true),
      ('lovable', 'Lovable', 'tolerated', true),
      ('replit', 'Replit', 'tolerated', true),
      ('zapier', 'Zapier', 'tolerated', true),
      ('make', 'Make', 'tolerated', true),
      ('n8n', 'n8n', 'tolerated', true),
      ('idavoll', 'Idavoll', 'tolerated', true),
      ('other', 'Other', 'review', true)
    """

    execute "UPDATE assets SET platform_id = (SELECT id FROM platforms WHERE key = 'other')"

    alter table(:assets) do
      modify :platform_id,
             references(:platforms,
               column: :id,
               name: "assets_platform_id_fkey",
               type: :uuid,
               prefix: "public",
               on_delete: :restrict
             ),
             null: false
    end
  end

  def down do
    drop constraint(:assets, "assets_platform_id_fkey")

    alter table(:assets) do
      remove :platform_id
    end

    execute "DROP TRIGGER IF EXISTS platforms_versions_append_only ON platforms_versions"
    drop table(:platforms_versions)
    drop constraint(:platforms, :status_must_be_known)

    drop_if_exists unique_index(:platforms, [:name], name: "platforms_unique_name_index")

    drop_if_exists unique_index(:platforms, [:key], name: "platforms_unique_key_index")

    alter table(:platforms) do
      remove :updated_at
      remove :inserted_at
      remove :retired_at
      remove :builtin
      remove :block_registration
      remove :status
      remove :name
      remove :key
    end

    drop table(:platforms)
  end
end
