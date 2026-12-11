defmodule Idavoll.Repo.Migrations.AddContentLanguage do
  @moduledoc """
  Declared language of a pasted snippet (spec 0012). Generated, then given a check constraint.
  """

  use Ecto.Migration

  def up do
    alter table(:assets) do
      add :content_language, :text, null: false, default: "text"
    end

    create constraint(:assets, :content_language_must_be_known,
             check:
               "content_language IN ('text','elixir','javascript','html','json','bash','python','sql','yaml','markdown')"
           )
  end

  def down do
    drop constraint(:assets, :content_language_must_be_known)

    alter table(:assets) do
      remove :content_language
    end
  end
end
