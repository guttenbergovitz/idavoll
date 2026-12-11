defmodule Idavoll.Catalogue.Changes.CreateFirstRevision do
  @moduledoc "Stores pasted text or an uploaded file as revision 1 in the asset's transaction (ADR 0005)."
  use Ash.Resource.Change

  alias Idavoll.Catalogue.Revisions

  @impl true
  def change(changeset, _opts, _context) do
    Ash.Changeset.after_action(changeset, fn changeset, asset ->
      create_revision(
        asset,
        Ash.Changeset.get_argument(changeset, :content),
        changeset.context[:artifact]
      )
    end)
  end

  defp create_revision(%{source_kind: :inline_text} = asset, content, nil)
       when is_binary(content) do
    with {:ok, _revision} <- Revisions.create(asset, 1, asset.owner_id, content, nil),
         do: {:ok, asset}
  end

  defp create_revision(%{source_kind: :stored_artifact} = asset, _content, artifact)
       when is_map(artifact) do
    with {:ok, _revision} <- Revisions.create(asset, 1, asset.owner_id, nil, artifact),
         do: {:ok, asset}
  end

  defp create_revision(asset, _content, _artifact), do: {:ok, asset}
end
