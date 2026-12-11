defmodule Idavoll.Catalogue.Revisions do
  @moduledoc "Creates an immutable revision for pasted text or an uploaded file (ADR 0005)."

  alias Idavoll.Catalogue.{ArtifactFile, ArtifactStorage, AssetRevision}

  @doc "Pasted text, or an artifact kept by `Changes.ValidateArtifact` (`%{meta:, data:}`)."
  def create(asset, number, created_by_id, content, artifact)

  def create(asset, number, created_by_id, content, nil) do
    insert(%{asset_id: asset.id, number: number, content: content, created_by_id: created_by_id})
  end

  def create(asset, number, created_by_id, _content, %{meta: meta, data: data}) do
    with :ok <- check_total(asset, meta),
         {:ok, revision} <-
           insert(%{
             asset_id: asset.id,
             number: number,
             created_by_id: created_by_id,
             content_sha256: Base.encode16(meta.sha256, case: :lower)
           }),
         :ok <- ArtifactStorage.put(revision.id, asset.id, meta, data) do
      {:ok, revision}
    end
  end

  defp insert(params) do
    AssetRevision
    |> Ash.Changeset.for_create(:create, params)
    # Server-computed child row of an asset action the policy has already authorised.
    |> Ash.create(authorize?: false)
  end

  defp check_total(asset, meta) do
    if ArtifactStorage.total_size(asset.id) + meta.size > ArtifactFile.max_asset_bytes() do
      {:error,
       Ash.Error.Changes.InvalidArgument.exception(
         field: :file,
         message: "an asset can hold at most 25 MB of files in total"
       )}
    else
      :ok
    end
  end
end
