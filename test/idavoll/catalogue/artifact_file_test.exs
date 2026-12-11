defmodule Idavoll.Catalogue.ArtifactFileTest do
  use ExUnit.Case, async: true

  alias Idavoll.Catalogue.ArtifactFile

  @pdf "%PDF-1.7\n1 0 obj\n<<>>\nendobj\n%%EOF"
  @zip <<"PK", 3, 4, 20, 0, 0, 0, 8, 0, 1, 2, 3, 4>>
  @elf <<0x7F, "ELF", 2, 1, 1, 0, 0, 0, 0, 0>>
  @macho <<0xCF, 0xFA, 0xED, 0xFE, 7, 0, 0, 1>>
  @pe <<"MZ", 0x90, 0, 3, 0, 0, 0>>

  describe "validate/2 accepts" do
    test "text, pdf and zip files with the detected media type and a 32 byte hash" do
      assert {:ok, file} = ArtifactFile.validate("notes.md", "# Hello\n")
      assert %{filename: "notes.md", media_type: "text/markdown", size: 8, text?: true} = file
      assert file.sha256 == :crypto.hash(:sha256, "# Hello\n")
      assert byte_size(file.sha256) == 32

      assert {:ok, %{media_type: "application/pdf", text?: false}} =
               ArtifactFile.validate("report.PDF", @pdf)

      assert {:ok, %{media_type: "application/zip", text?: false}} =
               ArtifactFile.validate("bundle.zip", @zip)
    end

    test "every allowed text extension" do
      for ext <- ~w(txt md csv json yaml yml html js py sh) do
        assert {:ok, %{text?: true}} = ArtifactFile.validate("file.#{ext}", "plain text\n"),
               "extension #{ext}"
      end
    end
  end

  describe "validate/2 rejects" do
    test "an empty file" do
      assert {:error, message} = ArtifactFile.validate("empty.txt", "")
      assert message =~ "empty"
    end

    test "a file over 5 MB, and accepts exactly 5 MB" do
      limit = ArtifactFile.max_file_bytes()
      assert limit == 5 * 1024 * 1024

      assert {:ok, _} = ArtifactFile.validate("big.txt", String.duplicate("a", limit))

      assert {:error, message} =
               ArtifactFile.validate("big.txt", String.duplicate("a", limit + 1))

      assert message =~ "5 MB"
    end

    test "extensions that are not allowed, or missing" do
      for name <- ["tool.exe", "setup.bat", "image.png", "archive.tar.gz", "README", "x.txt.exe"] do
        assert {:error, message} = ArtifactFile.validate(name, "hello"), name
        assert message =~ "not allowed"
      end
    end

    test "executables by magic bytes, whatever the extension" do
      for {name, bytes} <- [
            {"a.txt", @elf <> "text"},
            {"a.pdf", @elf},
            {"a.zip", @macho},
            {"a.js", @pe <> "text"}
          ] do
        assert {:error, message} = ArtifactFile.validate(name, bytes), name
        assert message =~ "executable"
      end
    end

    test "a .txt that is a zip, and a .pdf that is not a PDF" do
      assert {:error, _} = ArtifactFile.validate("sneaky.txt", @zip)
      assert {:error, _} = ArtifactFile.validate("sneaky.txt", @pdf)
      assert {:error, message} = ArtifactFile.validate("fake.pdf", "just text")
      assert message =~ "PDF"
      assert {:error, message} = ArtifactFile.validate("fake.zip", "just text")
      assert message =~ "zip"
      assert {:error, _} = ArtifactFile.validate("fake.zip", @pdf)
    end

    test "text that is not UTF-8 or contains NUL bytes" do
      assert {:error, message} = ArtifactFile.validate("a.csv", <<0xFF, 0xFE, "x">>)
      assert message =~ "UTF-8"
      assert {:error, _} = ArtifactFile.validate("a.txt", "abc\0def")
    end
  end

  describe "sanitise_name/1" do
    test "reduces paths to a safe base name" do
      assert ArtifactFile.sanitise_name("../../etc/passwd") == "passwd"
      assert ArtifactFile.sanitise_name("C:\\Users\\me\\report.pdf") == "report.pdf"
      assert ArtifactFile.sanitise_name("/abs/path/run.sh") == "run.sh"
    end

    test "removes control characters, quotes and line breaks" do
      assert ArtifactFile.sanitise_name("a\r\nSet-Cookie: x=1\0.txt") == "aSet-Cookie x=1.txt"
      assert ArtifactFile.sanitise_name(~s(we"ird\t;name.txt)) == "weird;name.txt"
    end

    test "bounds the length and keeps the extension" do
      name = ArtifactFile.sanitise_name(String.duplicate("a", 500) <> ".md")
      assert String.length(name) <= 100
      assert String.ends_with?(name, ".md")
    end

    test "keeps unicode and falls back for empty names" do
      assert ArtifactFile.sanitise_name("zażółć gęślą.txt") == "zażółć gęślą.txt"
      assert ArtifactFile.sanitise_name("...") == "file"
      assert ArtifactFile.sanitise_name("") == "file"
      assert ArtifactFile.sanitise_name(nil) == "file"
    end
  end

  describe "download_content_type/1" do
    test "is octet-stream for active content and the real type otherwise" do
      for type <- ~w(text/html text/javascript text/x-python application/x-sh application/zip) do
        assert ArtifactFile.download_content_type(type) == "application/octet-stream"
      end

      for type <-
            ~w(text/plain text/markdown text/csv application/json application/yaml application/pdf) do
        assert ArtifactFile.download_content_type(type) == type
      end
    end
  end
end
