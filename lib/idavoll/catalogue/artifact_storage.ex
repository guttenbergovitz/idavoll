defmodule Idavoll.Catalogue.ArtifactStorage do
  @moduledoc """
  Where uploaded bytes live (ADR 0005). The only implementation is PostgreSQL; an object store
  can implement this behaviour later without touching the asset model.

  Storage does no authorisation: callers must have read the revision through
  `Idavoll.Catalogue` first, which applies the asset policies.
  """

  @type file :: %{
          filename: String.t(),
          media_type: String.t(),
          size: pos_integer(),
          sha256: <<_::256>>
        }

  @callback put(revision_id :: String.t(), asset_id :: String.t(), file(), bytes :: binary()) ::
              :ok | {:error, term()}
  @callback fetch(revision_id :: String.t()) :: {:ok, binary()} | {:error, :not_found}
  @callback fetch_text(
              revision_id :: String.t(),
              offset :: non_neg_integer(),
              length :: pos_integer()
            ) ::
              {:ok, %{text: String.t(), total_length: non_neg_integer(), suspicious?: boolean()}}
              | {:error, :not_found}
  @callback total_size(asset_id :: String.t()) :: non_neg_integer()

  def put(revision_id, asset_id, file, bytes),
    do: implementation().put(revision_id, asset_id, file, bytes)

  def fetch(revision_id), do: implementation().fetch(revision_id)

  @doc "At most `length` characters from `offset` of a UTF-8 text file, read without loading all bytes."
  def fetch_text(revision_id, offset, length),
    do: implementation().fetch_text(revision_id, offset, length)

  def total_size(asset_id), do: implementation().total_size(asset_id)

  defp implementation,
    do: Application.get_env(:idavoll, :artifact_storage, __MODULE__.Postgres)
end
