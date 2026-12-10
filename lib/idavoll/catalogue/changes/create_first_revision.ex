defmodule Idavoll.Catalogue.Changes.CreateFirstRevision do
  @moduledoc "Stores pasted content as revision 1 in the same transaction as the asset (ADR 0005)."
  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    Ash.Changeset.after_action(changeset, fn changeset, asset ->
      create_revision(asset, Ash.Changeset.get_argument(changeset, :content))
    end)
  end

  defp create_revision(%{source_kind: :inline_text} = asset, content) when is_binary(content) do
    result =
      Idavoll.Catalogue.AssetRevision
      |> Ash.Changeset.for_create(:create, %{
        asset_id: asset.id,
        number: 1,
        content: content,
        created_by_id: asset.owner_id
      })
      # Server-computed child row of an asset the actor just created.
      |> Ash.create(authorize?: false)

    with {:ok, _revision} <- result, do: {:ok, asset}
  end

  defp create_revision(asset, _content), do: {:ok, asset}
end
