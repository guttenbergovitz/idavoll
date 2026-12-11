defmodule Idavoll.Catalogue.Validations.RevisionMatchesSource do
  @moduledoc "A new revision carries pasted text or a file, matching the asset's source kind."
  use Ash.Resource.Validation

  @impl true
  def validate(changeset, _opts, _context) do
    content = Ash.Changeset.get_argument(changeset, :content)
    file = Ash.Changeset.get_argument(changeset, :file)

    case {changeset.data.source_kind, is_nil(content), is_nil(file)} do
      {:inline_text, false, true} -> :ok
      {:inline_text, true, _} -> {:error, field: :content, message: "paste the content to share"}
      {:inline_text, false, false} -> file_error("only assets with stored files take a file")
      {:stored_artifact, true, false} -> :ok
      {:stored_artifact, _, true} -> {:error, field: :file, message: "choose a file to upload"}
      {:stored_artifact, false, false} -> file_error("send either text or a file, not both")
      _ -> {:error, message: "only pasted content and uploaded files have revisions"}
    end
  end

  defp file_error(message), do: {:error, field: :file, message: message}
end
