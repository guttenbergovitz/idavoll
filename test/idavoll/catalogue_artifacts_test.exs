defmodule Idavoll.CatalogueArtifactsTest do
  use Idavoll.DataCase, async: false

  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue
  alias Idavoll.Catalogue.ArtifactFile
  alias Idavoll.Catalogue.ArtifactStorage
  alias Idavoll.Catalogue.Errors.SecretRisk

  @pdf "%PDF-1.7\n1 0 obj\n<<>>\nendobj\n%%EOF"

  setup do
    owner = user_fixture()
    %{owner: owner, scope: scope_for(owner)}
  end

  defp params(file, attrs \\ %{}) do
    Map.merge(
      %{
        title: "Quarterly figures",
        summary: "The numbers behind the quarterly review",
        asset_type: :document,
        registered_via: :upload,
        source_kind: :stored_artifact,
        file: file,
        access_methods: [%{kind: :download, label: "Download"}]
      },
      attrs
    )
  end

  defp file(name, data), do: %{filename: name, data: data}

  defp register!(scope, file, attrs \\ %{}) do
    {:ok, asset} = Catalogue.register_asset(scope, params(file, attrs))
    {:ok, asset} = Catalogue.get_asset(scope, asset.id)
    asset
  end

  defp artifact_rows(asset_id) do
    Repo.all(
      from a in "asset_artifacts",
        where: a.asset_id == type(^asset_id, :binary_id),
        order_by: a.inserted_at,
        select: %{filename: a.filename, media_type: a.media_type, size: a.size_bytes}
    )
  end

  defp versions(asset_id) do
    Repo.all(
      from v in "assets_versions",
        where: v.version_source_id == type(^asset_id, :binary_id),
        order_by: v.version_inserted_at,
        select: %{changes: v.changes, details: v.details}
    )
  end

  describe "register with a file" do
    test "stores bytes and metadata on revision 1", %{scope: scope} do
      asset = register!(scope, file("../notes.md", "# Notes\n"))

      assert asset.source_kind == :stored_artifact
      assert asset.registered_via == :upload
      assert [revision] = asset.revisions
      assert revision.number == 1
      assert revision.content == nil

      assert revision.content_sha256 ==
               Base.encode16(:crypto.hash(:sha256, "# Notes\n"), case: :lower)

      assert %{filename: "notes.md", media_type: "text/markdown", size_bytes: 8} =
               revision.artifact

      assert {:ok, "# Notes\n"} = ArtifactStorage.fetch(revision.id)
      assert [%{filename: "notes.md", size: 8}] = artifact_rows(asset.id)
    end

    test "the bytes are not part of the loaded artifact or the history", %{scope: scope} do
      asset = register!(scope, file("data.csv", "a,b\n1,2\n"))
      [revision] = asset.revisions

      assert %Ash.NotLoaded{} = revision.artifact.data
      [version] = versions(asset.id)
      refute inspect(version) =~ "1,2"
      assert %{"artifact" => artifact} = version.details
      refute Map.has_key?(artifact, "filename")
      assert artifact["media_type"] == "text/csv"
      assert artifact["size"] == 8
      assert artifact["sha256"] == revision.content_sha256
    end

    test "requires a file for stored_artifact and rejects one for other kinds", %{scope: scope} do
      assert {:error, error} = Catalogue.register_asset(scope, params(nil))
      assert Exception.message(error) =~ "file"

      assert {:error, error} =
               Catalogue.register_asset(
                 scope,
                 params(file("a.txt", "x"), %{source_kind: :inline_text, content: "x"})
               )

      assert Exception.message(error) =~ "file"
      assert {:ok, []} = Catalogue.list_my_assets(scope)
    end

    test "an invalid file stores nothing", %{scope: scope} do
      for bad <- [
            file("a.exe", "hello"),
            file("empty.txt", ""),
            file("fake.pdf", "text"),
            file("a.txt", <<0x7F, "ELF", 1, 2, 3>>),
            file("big.txt", String.duplicate("a", ArtifactFile.max_file_bytes() + 1))
          ] do
        assert {:error, %Ash.Error.Invalid{}} = Catalogue.register_asset(scope, params(bad))
      end

      assert {:ok, []} = Catalogue.list_my_assets(scope)
      assert Repo.aggregate("asset_artifacts", :count) == 0
    end

    test "a file given as string keys works too (web layer)", %{scope: scope} do
      assert {:ok, _} =
               Catalogue.register_asset(
                 scope,
                 params(%{"filename" => "a.txt", "data" => "hello"})
               )
    end
  end

  describe "new file revisions" do
    test "add revision 2 and keep revision 1 unchanged", %{scope: scope} do
      asset = register!(scope, file("v1.txt", "first"))

      assert {:ok, _} = Catalogue.replace_content(scope, asset, nil, file: file("v2.pdf", @pdf))
      {:ok, asset} = Catalogue.get_asset(scope, asset.id)

      assert [%{number: 2} = second, %{number: 1} = first] = asset.revisions
      assert second.artifact.media_type == "application/pdf"
      assert {:ok, "first"} = ArtifactStorage.fetch(first.id)
      assert {:ok, @pdf} = ArtifactStorage.fetch(second.id)
    end

    test "only the owner may add one", %{scope: scope} do
      asset = register!(scope, file("v1.txt", "first"))
      other = scope_for(user_fixture())

      assert {:error, %Ash.Error.Forbidden{}} =
               Catalogue.replace_content(other, asset, nil, file: file("v2.txt", "x"))

      assert Repo.aggregate("asset_artifacts", :count) == 1
    end

    test "the asset stays within 25 MB in total across revisions", %{scope: scope} do
      limit = ArtifactFile.max_file_bytes()
      assert ArtifactFile.max_asset_bytes() == 5 * limit

      asset = register!(scope, file("v1.txt", String.duplicate("a", limit)))

      asset =
        Enum.reduce(2..5, asset, fn n, asset ->
          assert {:ok, _} =
                   Catalogue.replace_content(scope, asset, nil,
                     file: file("v#{n}.txt", String.duplicate(<<?a + n>>, limit))
                   )

          asset
        end)

      assert {:error, error} =
               Catalogue.replace_content(scope, asset, nil,
                 file: file("v6.txt", String.duplicate("z", 10))
               )

      assert Exception.message(error) =~ "25 MB"
      assert length(artifact_rows(asset.id)) == 5
    end

    test "a text asset cannot take a file and a file asset cannot take pasted text", %{
      scope: scope
    } do
      file_asset = register!(scope, file("v1.txt", "first"))

      assert {:error, _} = Catalogue.replace_content(scope, file_asset, "pasted")

      {:ok, text_asset} =
        Catalogue.register_asset(scope, %{
          title: "A snippet",
          summary: "Pasted text",
          asset_type: :snippet,
          registered_via: :snippet,
          source_kind: :inline_text,
          content: "hi"
        })

      assert {:error, _} =
               Catalogue.replace_content(scope, text_asset, nil, file: file("a.txt", "x"))
    end

    test "a retired asset takes no new file", %{scope: scope} do
      asset = register!(scope, file("v1.txt", "first"))
      {:ok, retired} = Catalogue.retire_asset(scope, asset)

      assert {:error, _} =
               Catalogue.replace_content(scope, retired, nil, file: file("v2.txt", "second"))
    end
  end

  describe "secret warning (spec 0009)" do
    @secret "AKIA" <> String.duplicate("Q7", 8)

    test "a text upload with a credential is rejected until confirmed", %{scope: scope} do
      attrs = params(file("config.txt", "key = #{@secret}\n"))
      assert {:error, %Ash.Error.Invalid{errors: errors}} = Catalogue.register_asset(scope, attrs)
      assert Enum.any?(errors, &match?(%SecretRisk{hits: [{:file, :aws_access_key_id} | _]}, &1))
      refute inspect(errors) =~ @secret
      assert Repo.aggregate("asset_artifacts", :count) == 0

      assert {:ok, asset} =
               Catalogue.register_asset(scope, Map.put(attrs, :confirm_secret_risk, true))

      [version] = versions(asset.id)

      assert [%{"field" => "file", "pattern" => "aws_access_key_id"} | _] =
               version.details["secret_warning_confirmed"]
    end

    test "a credential in the file name is detected, even for binary files", %{scope: scope} do
      attrs = params(file("#{@secret}.pdf", @pdf))
      assert {:error, %Ash.Error.Invalid{errors: errors}} = Catalogue.register_asset(scope, attrs)
      assert Enum.any?(errors, &match?(%SecretRisk{hits: [{:filename, :aws_access_key_id}]}, &1))
      refute inspect(errors) =~ @secret
      assert Repo.aggregate("asset_artifacts", :count) == 0
    end

    test "binary files are not scanned", %{scope: scope} do
      assert {:ok, _} =
               Catalogue.register_asset(scope, params(file("a.pdf", @pdf <> "\n" <> @secret)))
    end
  end

  describe "redaction of file names (spec 0007)" do
    @name_secret "hunter2-very-secret"

    defp name_text(asset_id) do
      [filename] = Enum.map(artifact_rows(asset_id), & &1.filename)
      filename
    end

    defp details_text(asset_id), do: inspect(Enum.map(versions(asset_id), & &1.details))

    test "scrubs the stored name, keeping the extension; the audit trail never held it", %{
      scope: scope
    } do
      asset = register!(scope, file("report-#{@name_secret}.txt", "plain"))
      refute details_text(asset.id) =~ @name_secret

      assert {:ok, result} = Catalogue.redact(scope, asset.id, @name_secret)
      assert result.replacements["filenames"] == 1

      name = name_text(asset.id)
      refute name =~ @name_secret
      assert name =~ ~r/^report-.*\.txt$/
      refute details_text(asset.id) =~ @name_secret
    end

    test "uses a placeholder when the secret swallows the extension", %{scope: scope} do
      asset = register!(scope, file("data-#{@name_secret}.csv", "a,b\n"))

      assert {:ok, _} = Catalogue.redact(scope, asset.id, "#{@name_secret}.csv")

      assert name_text(asset.id) == "redacted.csv"
      refute details_text(asset.id) =~ @name_secret
      assert {:ok, revised} = Catalogue.get_asset(scope, asset.id)

      assert [%{artifact: %{filename: "redacted.csv", media_type: "text/csv"}}] =
               revised.revisions
    end
  end

  describe "query logging" do
    @describetag :capture_log

    test "file bytes never reach the Ecto debug log", %{scope: scope} do
      previous = Logger.level()
      Logger.configure(level: :debug)
      on_exit(fn -> Logger.configure(level: previous) end)

      log =
        ExUnit.CaptureLog.capture_log([level: :debug], fn ->
          asset = register!(scope, file("n.txt", "needle-in-bytes-1"))
          {:ok, _} = Catalogue.redact(scope, asset.id, "needle-in-bytes-1")
          {:ok, [revision]} = {:ok, asset.revisions}
          ArtifactStorage.fetch(revision.id)
          ArtifactStorage.fetch_text(revision.id, 0, 10)
        end)

      assert log =~ "INSERT INTO \"assets\""
      refute log =~ "needle-in-bytes"
    end
  end

  describe "redacted names" do
    test "the final name never contains the secret" do
      assert ArtifactFile.redact_name("secret-ed.txt", "ed.txt", "[redacted:ab12cd34]") ==
               "file.txt"

      for {name, secret} <- [
            {"secret-ed.txt", "ed.txt"},
            {"redacted.txt", "redacted"},
            {"file.csv", "file.csv"},
            {"aaaaaaaa.txt", "aaaaaa"}
          ] do
        refute ArtifactFile.redact_name(name, secret, "[redacted:ab12cd34]") =~ secret
        assert ArtifactFile.redact_name(name, secret, "[redacted:ab12cd34]") =~ ~r/\.(txt|csv)$/
      end
    end
  end

  describe "query logging of file names" do
    test "the file name stays out of the Ecto debug log", %{scope: scope} do
      previous = Logger.level()
      Logger.configure(level: :debug)
      on_exit(fn -> Logger.configure(level: previous) end)

      log =
        ExUnit.CaptureLog.capture_log([level: :debug], fn ->
          register!(scope, file("needle-name-9.txt", "plain"))
        end)

      assert log =~ "assets_versions"
      refute log =~ "needle-name-9"
    end
  end

  describe "redaction growth" do
    test "a valid file may grow past 5 MB when a short secret becomes the marker", %{scope: scope} do
      data = String.duplicate("sekret", div(4 * 1024 * 1024, 6))
      asset = register!(scope, file("big.txt", data))

      assert {:ok, _} = Catalogue.redact(scope, asset.id, "sekret")
      [%{size: size}] = artifact_rows(asset.id)
      assert size > ArtifactFile.max_file_bytes()
      assert size <= ArtifactFile.max_redacted_bytes()
    end

    test "a result over the ceiling is refused with a clear error and changes nothing", %{
      scope: scope
    } do
      # A row this large cannot come from an upload; it stands in for any future growth path.
      data = String.duplicate("sekret", div(15 * 1024 * 1024, 6))

      {:ok, asset} =
        Catalogue.register_asset(scope, %{
          title: "Pasted notes",
          summary: "Text with a file row added directly",
          asset_type: :document,
          registered_via: :upload,
          source_kind: :inline_text,
          content: "plain notes",
          access_methods: [%{kind: :download, label: "Download"}]
        })

      {:ok, asset} = Catalogue.get_asset(scope, asset.id)
      [revision] = asset.revisions

      # New files are capped at 5 MB by the database, so the row is grown in place, the way a
      # redaction grows it.
      small = "sekret"

      Repo.insert_all(
        "asset_artifacts",
        [
          %{
            id: Ecto.UUID.bingenerate(),
            asset_id: Ecto.UUID.dump!(asset.id),
            revision_id: Ecto.UUID.dump!(revision.id),
            filename: "big.txt",
            media_type: "text/plain",
            size_bytes: byte_size(small),
            sha256: :crypto.hash(:sha256, small),
            data: small,
            inserted_at: DateTime.utc_now()
          }
        ]
      )

      Repo.query!("SELECT set_config('idavoll.redaction', 'on', true)", [])

      Repo.query!(
        "UPDATE asset_artifacts SET data = $1, size_bytes = $2, sha256 = $3 WHERE revision_id = $4",
        [data, byte_size(data), :crypto.hash(:sha256, data), Ecto.UUID.dump!(revision.id)]
      )

      Repo.query!("SELECT set_config('idavoll.redaction', '', true)", [])

      assert {:error, %Ash.Changeset{errors: [error]}} =
               Catalogue.redact(scope, asset.id, "sekret")

      assert error.message =~ "16 MB"
      assert [%{size: size}] = artifact_rows(asset.id)
      assert size == byte_size(data)
    end
  end

  describe "redaction and the asset total" do
    test "the files of one asset may not grow past 64 MB through redaction", %{scope: scope} do
      data = String.duplicate("sekret", div(5_000_000, 6))
      asset = register!(scope, file("v1.txt", data))

      asset =
        Enum.reduce(2..5, asset, fn n, asset ->
          assert {:ok, _} =
                   Catalogue.replace_content(scope, asset, nil,
                     file: %{filename: "v#{n}.txt", data: data <> "#{n}"}
                   )

          {:ok, asset} = Catalogue.get_asset(scope, asset.id)
          asset
        end)

      assert {:error, %Ash.Changeset{errors: [error]}} =
               Catalogue.redact(scope, asset.id, "sekret")

      assert error.message =~ "64 MB"
      assert Enum.all?(artifact_rows(asset.id), &(&1.size > byte_size(data) - 1))
    end
  end

  describe "validation edge cases" do
    test "an extension longer than the name limit is rejected, not a crash" do
      assert {:error, message} = ArtifactFile.validate("a." <> String.duplicate("x", 150), "abc")
      assert message =~ "not allowed"
    end
  end

  describe "database constraints" do
    setup %{scope: scope} do
      asset = register!(scope, file("v1.txt", "first"))
      [revision] = asset.revisions
      %{asset: asset, revision: revision}
    end

    defp insert_artifact(asset, revision, overrides) do
      row =
        Map.merge(
          %{
            id: Ecto.UUID.bingenerate(),
            asset_id: Ecto.UUID.dump!(asset.id),
            revision_id: Ecto.UUID.dump!(revision.id),
            filename: "x.txt",
            media_type: "text/plain",
            size_bytes: 3,
            sha256: :crypto.hash(:sha256, "abc"),
            data: "abc",
            inserted_at: DateTime.utc_now()
          },
          overrides
        )

      Repo.insert_all("asset_artifacts", [row], mode: :savepoint)
    end

    test "one artifact per revision", %{asset: asset, revision: revision} do
      assert_raise Postgrex.Error, ~r/unique|duplicate/, fn ->
        insert_artifact(asset, revision, %{})
      end
    end

    test "empty, oversized and badly hashed rows are rejected", %{
      asset: asset,
      revision: revision
    } do
      for overrides <- [
            %{size_bytes: 0, data: ""},
            %{
              size_bytes: 16 * 1024 * 1024 + 1,
              data: String.duplicate("a", 16 * 1024 * 1024 + 1)
            },
            %{sha256: "short"},
            %{size_bytes: 99}
          ] do
        assert_raise Postgrex.Error, ~r/check constraint|at most 5 MB/, fn ->
          insert_artifact(asset, revision, overrides)
        end
      end
    end

    test "a new file over 5 MB is refused by the database itself (bead idavoll-96p)", %{
      asset: asset,
      revision: revision
    } do
      data = String.duplicate("a", 5 * 1024 * 1024 + 1)

      assert_raise Postgrex.Error, ~r/a new file may be at most 5 MB/, fn ->
        insert_artifact(asset, revision, %{
          size_bytes: byte_size(data),
          data: data,
          sha256: :crypto.hash(:sha256, data)
        })
      end
    end

    test "rows cannot be updated or deleted outside an audited redaction", %{revision: revision} do
      id = Ecto.UUID.dump!(revision.id)

      assert_raise Postgrex.Error, ~r/append-only/, fn ->
        Repo.query!("UPDATE asset_artifacts SET data = 'x' WHERE revision_id = $1", [id],
          mode: :savepoint
        )
      end

      assert_raise Postgrex.Error, ~r/append-only/, fn ->
        Repo.query!("DELETE FROM asset_artifacts WHERE revision_id = $1", [id], mode: :savepoint)
      end
    end
  end
end
