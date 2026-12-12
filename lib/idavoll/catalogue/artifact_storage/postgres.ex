defmodule Idavoll.Catalogue.ArtifactStorage.Postgres do
  @moduledoc "Stores artifact bytes in the `asset_artifacts` table (ADR 0005, spec 0010)."
  @behaviour Idavoll.Catalogue.ArtifactStorage

  import Ecto.Query, only: [from: 2]

  alias Idavoll.Catalogue.ArtifactFile
  alias Idavoll.Repo

  # Control characters other than tab and line breaks, and bidirectional overrides (Trojan Source).
  @suspicious "[\\x01-\\x08\\x0B\\x0C\\x0E-\\x1F\\x7F\\u202A-\\u202E\\u2066-\\u2069]"

  # Queries that carry file bytes are never logged: Ecto's debug log would print them.
  @impl true
  def put(revision_id, asset_id, file, bytes) do
    row = %{
      id: Ash.UUIDv7.bingenerate(),
      revision_id: Ecto.UUID.dump!(revision_id),
      asset_id: Ecto.UUID.dump!(asset_id),
      filename: file.filename,
      media_type: file.media_type,
      size_bytes: file.size,
      sha256: file.sha256,
      data: bytes,
      inserted_at: DateTime.utc_now()
    }

    # Counted once here, so chunked reads do not count and scan the whole text each time.
    row =
      if ArtifactFile.text?(file.media_type),
        do:
          Map.merge(row, %{
            text_length: code_points(bytes),
            text_suspicious: ArtifactFile.suspicious?(bytes)
          }),
        else: row

    case Repo.insert_all("asset_artifacts", [row], log: false) do
      {1, _} -> :ok
      _ -> {:error, :not_stored}
    end
  end

  # Offsets count code points, as PostgreSQL's char_length does, not graphemes: "e" with a
  # combining accent is two.
  defp code_points(text), do: text |> String.codepoints() |> length()

  @impl true
  def fetch(revision_id) do
    case Repo.one(
           from(a in "asset_artifacts",
             where: a.revision_id == type(^revision_id, :binary_id),
             select: a.data
           ),
           log: false
         ) do
      nil -> {:error, :not_found}
      data -> {:ok, data}
    end
  end

  # ponytail: the length and the control-character flag are stored (bead idavoll-15j), but the
  # slice itself still decodes the stored bytes to text. Ceiling: one decode of at most 16 MB per
  # chunk. Upgrade path: store the text in a `text` column with external storage, which
  # PostgreSQL can slice without reading the whole value.
  @impl true
  def fetch_text(revision_id, offset, length) do
    result =
      Repo.query(
        """
        SELECT substr(convert_from(data, 'UTF8'), $2, $3),
               COALESCE(text_length, char_length(convert_from(data, 'UTF8'))),
               COALESCE(text_suspicious, convert_from(data, 'UTF8') ~ $4)
        FROM asset_artifacts WHERE revision_id = $1
        """,
        [Ecto.UUID.dump!(revision_id), offset + 1, length, @suspicious],
        log: false
      )

    case result do
      {:ok, %{rows: [[text, total, suspicious?]]}} ->
        {:ok, %{text: text, total_length: total, suspicious?: suspicious?}}

      _ ->
        {:error, :not_found}
    end
  end

  @impl true
  def total_size(asset_id) do
    Repo.one(
      from a in "asset_artifacts",
        where: a.asset_id == type(^asset_id, :binary_id),
        select: coalesce(sum(a.size_bytes), 0)
    )
    |> to_integer()
  end

  defp to_integer(%Decimal{} = decimal), do: Decimal.to_integer(decimal)
  defp to_integer(integer) when is_integer(integer), do: integer
end
