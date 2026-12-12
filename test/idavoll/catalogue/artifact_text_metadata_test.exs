defmodule Idavoll.Catalogue.ArtifactTextMetadataTest do
  # Bead idavoll-15j: length and control-character flag are stored, not recomputed per chunk.
  use Idavoll.DataCase, async: false

  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue
  alias Idavoll.Catalogue.ArtifactStorage

  setup do
    owner = user_fixture()
    %{scope: scope_for(owner)}
  end

  defp register(scope, name, data) do
    {:ok, asset} =
      Catalogue.register_asset(scope, %{
        title: "Notes #{System.unique_integer([:positive])}",
        summary: "Some notes",
        asset_type: :document,
        registered_via: :upload,
        source_kind: :stored_artifact,
        file: %{filename: name, data: data},
        access_methods: [%{kind: :download, label: "Download"}],
        confirm_secret_risk: true
      })

    {:ok, asset} = Catalogue.get_asset(scope, asset.id)
    {asset, hd(asset.revisions)}
  end

  defp metadata(revision) do
    %{rows: [row]} =
      Repo.query!(
        "SELECT text_length, text_suspicious FROM asset_artifacts WHERE revision_id = $1",
        [Ecto.UUID.dump!(revision.id)]
      )

    row
  end

  test "a text file stores its length in characters and its control-character flag", %{
    scope: scope
  } do
    {_, plain} = register(scope, "plain.md", "héllo wörld\n")
    assert metadata(plain) == [12, false]

    {_, tricky} = register(scope, "tricky.txt", "ok\u202Eevil")
    assert metadata(tricky) == [7, true]

    # Code points, like PostgreSQL and the chunk offsets: "e" plus a combining accent is two.
    {_, decomposed} = register(scope, "accents.txt", "e\u0301e\u0301")
    assert metadata(decomposed) == [4, false]
  end

  test "binary files have no text metadata", %{scope: scope} do
    {_, pdf} = register(scope, "a.pdf", "%PDF-1.7\n1 0 obj\n<<>>\nendobj\n%%EOF")
    assert metadata(pdf) == [nil, nil]
  end

  test "chunks use the stored values", %{scope: scope} do
    {_, revision} = register(scope, "plain.md", "héllo wörld\n")

    # Change the stored values: a chunk read that recomputed them would not see this.
    Repo.query!("SELECT set_config('idavoll.redaction', 'on', true)", [])

    Repo.query!(
      "UPDATE asset_artifacts SET text_length = 99, text_suspicious = true WHERE revision_id = $1",
      [Ecto.UUID.dump!(revision.id)]
    )

    assert {:ok, %{text: "héllo", total_length: 99, suspicious?: true}} =
             ArtifactStorage.fetch_text(revision.id, 0, 5)
  end

  test "a row without stored values still reads correctly", %{scope: scope} do
    {_, revision} = register(scope, "plain.md", "héllo wörld\n")
    Repo.query!("SELECT set_config('idavoll.redaction', 'on', true)", [])

    Repo.query!(
      "UPDATE asset_artifacts SET text_length = NULL, text_suspicious = NULL WHERE revision_id = $1",
      [Ecto.UUID.dump!(revision.id)]
    )

    assert {:ok, %{text: "wörld", total_length: 12, suspicious?: false}} =
             ArtifactStorage.fetch_text(revision.id, 6, 5)
  end

  test "redaction keeps the stored values in step with the new text", %{scope: scope} do
    secret = "sensitive-value"
    {asset, revision} = register(scope, "notes.txt", "a #{secret} b")
    assert metadata(revision) == [String.length("a #{secret} b"), false]

    assert {:ok, _} = Catalogue.redact(scope, asset.id, secret)
    [length, false] = metadata(revision)
    {:ok, data} = ArtifactStorage.fetch(revision.id)
    assert length == data |> String.codepoints() |> length()
    # "a " + the 19-character marker + " b"
    assert length == 2 + 19 + 2
  end
end
