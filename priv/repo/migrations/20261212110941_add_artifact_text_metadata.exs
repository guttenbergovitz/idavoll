defmodule Idavoll.Repo.Migrations.AddArtifactTextMetadata do
  @moduledoc """
  Text files keep their length in characters and whether they contain control characters, so a
  chunked MCP read does not count and scan the whole text on every chunk (bead idavoll-15j).
  Both are set when a file is stored and when a redaction rewrites it. Existing text files are
  backfilled here, under the redaction flag that the append-only trigger accepts.
  """
  use Ecto.Migration

  @text_types ~w(text/plain text/markdown text/csv application/json application/yaml text/html
                 text/javascript text/x-python application/x-sh)
  @suspicious "[\\x01-\\x08\\x0B\\x0C\\x0E-\\x1F\\x7F\\u202A-\\u202E\\u2066-\\u2069]"

  def up do
    alter table(:asset_artifacts) do
      add :text_length, :integer
      add :text_suspicious, :boolean
    end

    execute(fn ->
      repo().query!("SELECT set_config('idavoll.redaction', 'on', true)", [])

      repo().query!(
        """
        UPDATE asset_artifacts
        SET text_length = char_length(convert_from(data, 'UTF8')),
            text_suspicious = convert_from(data, 'UTF8') ~ $2
        WHERE media_type = ANY($1)
        """,
        [@text_types, @suspicious]
      )

      repo().query!("SELECT set_config('idavoll.redaction', '', true)", [])
    end)
  end

  def down do
    alter table(:asset_artifacts) do
      remove :text_suspicious
      remove :text_length
    end
  end
end
