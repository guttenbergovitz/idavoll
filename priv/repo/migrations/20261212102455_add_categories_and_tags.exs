defmodule Idavoll.Repo.Migrations.AddCategoriesAndTags do
  @moduledoc """
  Categories and tags (spec 0014): the category table with append-only history, the built-in
  list, a required category on every asset (existing assets go to `other`), and free tags with
  a count limit and an index for filtering. Generated, then hand-edited so existing assets can
  be backfilled before the column becomes required.
  """

  use Ecto.Migration

  def up do
    create table(:categories, primary_key: false) do
      add :id, :uuid, null: false, default: fragment("uuid_generate_v7()"), primary_key: true
      add :key, :text, null: false
      add :name, :text, null: false
      add :builtin, :boolean, null: false, default: false
      add :retired_at, :utc_datetime_usec

      add :inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
    end

    create unique_index(:categories, [:key], name: "categories_unique_key_index")
    create unique_index(:categories, [:name], name: "categories_unique_name_index")

    create table(:categories_versions, primary_key: false) do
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
    CREATE TRIGGER categories_versions_append_only
    BEFORE UPDATE OR DELETE ON categories_versions
    FOR EACH ROW EXECUTE FUNCTION idavoll_reject_history_change();
    """

    execute """
    INSERT INTO categories (key, name, builtin) VALUES
      ('finance', 'Finance', true),
      ('hr-and-people', 'HR and people', true),
      ('sales', 'Sales', true),
      ('customer-service', 'Customer service', true),
      ('operations', 'Operations', true),
      ('reporting-and-data', 'Reporting and data', true),
      ('documents-and-writing', 'Documents and writing', true),
      ('engineering-and-it', 'Engineering and IT', true),
      ('marketing', 'Marketing', true),
      ('legal-and-compliance', 'Legal and compliance', true),
      ('other', 'Other', true)
    """

    alter table(:assets) do
      add :category_id, :uuid
      add :tags, {:array, :text}, null: false, default: []
    end

    execute "UPDATE assets SET category_id = (SELECT id FROM categories WHERE key = 'other')"

    alter table(:assets) do
      modify :category_id,
             references(:categories,
               column: :id,
               name: "assets_category_id_fkey",
               type: :uuid,
               prefix: "public",
               on_delete: :restrict
             ),
             null: false
    end

    create index(:assets, [:category_id])
    create index(:assets, [:tags], using: "GIN")

    create constraint(:assets, :at_most_ten_tags, check: "cardinality(tags) <= 10")
  end

  def down do
    drop constraint(:assets, :at_most_ten_tags)
    drop index(:assets, [:tags])
    drop index(:assets, [:category_id])
    drop constraint(:assets, "assets_category_id_fkey")

    alter table(:assets) do
      remove :category_id
      remove :tags
    end

    execute "DROP TRIGGER IF EXISTS categories_versions_append_only ON categories_versions"
    drop table(:categories_versions)
    drop table(:categories)
  end
end
