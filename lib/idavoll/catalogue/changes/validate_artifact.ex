defmodule Idavoll.Catalogue.Changes.ValidateArtifact do
  @moduledoc """
  Checks the uploaded `file` argument (spec 0010, section 1) before anything is written. A valid
  file is kept in the changeset context for the revision step; the paper trail version records
  its type, size and hash, never the bytes. The file name is left out so it does not appear
  in query logs or history copies; it lives only on the artifact row.
  """
  use Ash.Resource.Change

  alias Idavoll.Catalogue.ArtifactFile

  @impl true
  def change(changeset, _opts, _context) do
    case Ash.Changeset.get_argument(changeset, :file) do
      nil -> changeset
      file -> validate(changeset, file)
    end
  end

  defp validate(changeset, file) do
    case ArtifactFile.validate(field(file, :filename), field(file, :data)) do
      {:ok, meta} ->
        changeset
        |> Ash.Changeset.set_context(%{artifact: %{meta: meta, data: field(file, :data)}})
        |> put_details(%{
          "media_type" => meta.media_type,
          "size" => meta.size,
          "sha256" => Base.encode16(meta.sha256, case: :lower)
        })

      {:error, message} ->
        Ash.Changeset.add_error(changeset, field: :file, message: message)
    end
  end

  defp put_details(changeset, artifact) do
    metadata = Map.get(changeset.context, :paper_trail_metadata, %{})

    Ash.Changeset.set_context(changeset, %{
      paper_trail_metadata:
        Map.update(
          metadata,
          :details,
          %{"artifact" => artifact},
          &Map.put(&1, "artifact", artifact)
        )
    })
  end

  defp field(file, key) when is_map(file), do: Map.get(file, key) || Map.get(file, to_string(key))
  defp field(_file, _key), do: nil
end
