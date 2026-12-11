defmodule Idavoll.Catalogue.SkillArchiveTest do
  use ExUnit.Case, async: true

  alias Idavoll.Catalogue.SkillArchive

  @skill """
  ---
  name: weekly-report
  description: Builds the Monday numbers from the shared sheet
  ---
  # Weekly report

  Steps go here.
  """

  defp zip(files, options \\ []) do
    entries = Enum.map(files, fn {name, data} -> {String.to_charlist(name), data} end)
    {:ok, {_name, bytes}} = :zip.create(~c"skill.zip", entries, [:memory | options])
    bytes
  end

  # Rewrites the uncompressed size the central directory declares for the first entry.
  defp declare_size(bytes, size) do
    {position, _} = :binary.match(bytes, <<"PK", 1, 2>>)
    <<head::binary-size(position + 24), _old::little-32, tail::binary>> = bytes
    <<head::binary, size::little-32, tail::binary>>
  end

  test "reads name, description, text and file list of a valid skill" do
    assert {:ok, info} =
             SkillArchive.parse(zip([{"SKILL.md", @skill}, {"scripts/run.py", "x = 1"}]))

    assert info.name == "weekly-report"
    assert info.description == "Builds the Monday numbers from the shared sheet"
    assert info.skill_md == @skill
    assert Enum.sort(Enum.map(info.files, & &1.path)) == ["SKILL.md", "scripts/run.py"]
  end

  test "accepts SKILL.md inside the only top-level folder" do
    assert {:ok, %{name: "weekly-report"}} =
             SkillArchive.parse(zip([{"weekly/SKILL.md", @skill}, {"weekly/notes.md", "hi"}]))
  end

  test "rejects SKILL.md that is neither at the root nor in the only top folder" do
    assert {:error, message} = SkillArchive.parse(zip([{"a/SKILL.md", @skill}, {"b/x.md", "hi"}]))
    assert message =~ "no SKILL.md"
    assert {:error, _} = SkillArchive.parse(zip([{"a/b/SKILL.md", @skill}]))
  end

  test "rejects a missing SKILL.md" do
    assert {:error, message} = SkillArchive.parse(zip([{"README.md", "hi"}]))
    assert message =~ "no SKILL.md"
  end

  test "front matter: missing, unclosed, and missing fields are rejected" do
    assert {:error, m1} = SkillArchive.parse(zip([{"SKILL.md", "# no front matter"}]))
    assert m1 =~ "front matter"
    assert {:error, m2} = SkillArchive.parse(zip([{"SKILL.md", "---\nname: x\n"}]))
    assert m2 =~ "not closed"
    assert {:error, m3} = SkillArchive.parse(zip([{"SKILL.md", "---\nname: x\n---\nbody"}]))
    assert m3 =~ "name and a description"

    assert {:error, _} =
             SkillArchive.parse(zip([{"SKILL.md", "---\nname: \ndescription: d\n---"}]))
  end

  test "front matter understands quotes and folded blocks" do
    md = "---\nname: \"quoted\"\ndescription: >-\n  first line\n  second line\n---\nbody"

    assert {:ok, %{name: "quoted", description: "first line second line"}} =
             SkillArchive.parse(zip([{"SKILL.md", md}]))
  end

  test "rejects path traversal, absolute and backslash paths" do
    for path <- ["../evil.sh", "a/../../evil.sh", "a\\b.txt", "C:/x.txt"] do
      assert {:error, message} = SkillArchive.parse(zip([{"SKILL.md", @skill}, {path, "x"}]))
      assert message =~ "unsafe", path
    end
  end

  test "rejects an absolute path (patched in, as the zip library refuses to write one)" do
    bytes = zip([{"SKILL.md", @skill}, {"xetc/passwd", "x"}])
    patched = :binary.replace(bytes, "xetc/passwd", "/etc/passwd", [:global])
    assert {:error, message} = SkillArchive.parse(patched)
    assert message =~ "unsafe"
  end

  test "rejects duplicate paths" do
    assert {:error, message} =
             SkillArchive.parse(zip([{"SKILL.md", @skill}, {"SKILL.md", @skill}]))

    assert message =~ "twice"
  end

  test "rejects too many entries" do
    files = for i <- 1..(SkillArchive.max_entries() + 1), do: {"f#{i}.txt", "x"}
    assert {:error, message} = SkillArchive.parse(zip([{"SKILL.md", @skill} | files]))
    assert message =~ "more than #{SkillArchive.max_entries()}"
  end

  test "rejects a zip bomb by ratio without inflating it" do
    bomb = zip([{"SKILL.md", @skill}, {"zeros.txt", :binary.copy(<<0>>, 20 * 1024 * 1024)}])
    assert byte_size(bomb) < 100 * 1024
    assert {:error, message} = SkillArchive.parse(bomb)
    assert message =~ "zip bomb"
  end

  test "rejects an archive that expands beyond the total cap" do
    entries =
      for i <- 1..6, do: {"big#{i}.txt", :crypto.strong_rand_bytes(100) |> :binary.copy(100_000)}

    assert {:error, message} = SkillArchive.parse(zip([{"SKILL.md", @skill} | entries]))
    assert message =~ "expands to more than"
  end

  test "a lying size field cannot make it inflate more than declared" do
    big = "---\nname: n\ndescription: d\n---\n" <> String.duplicate("a", 200_000)
    bytes = declare_size(zip([{"SKILL.md", big}]), 200)
    assert {:error, message} = SkillArchive.parse(bytes)
    assert message =~ "larger than it declares" or message =~ "damaged"
  end

  test "SKILL.md over its size limit is rejected" do
    big =
      "---\nname: n\ndescription: d\n---\n" <>
        String.duplicate("a", SkillArchive.max_skill_md_bytes())

    assert {:error, message} = SkillArchive.parse(zip([{"SKILL.md", big}]))
    assert message =~ "larger than"
  end

  test "rejects invalid UTF-8 in SKILL.md and non-zip input" do
    assert {:error, _} = SkillArchive.parse(zip([{"SKILL.md", <<0xFF, 0xFE, "---">>}]))
    assert {:error, _} = SkillArchive.parse("not a zip at all")
    assert {:error, _} = SkillArchive.parse(<<>>)
  end

  test "parse never writes to the disk" do
    before = File.ls!(System.tmp_dir!()) |> Enum.sort()
    {:ok, _} = SkillArchive.parse(zip([{"SKILL.md", @skill}, {"x.sh", "echo hi"}]))
    assert File.ls!(System.tmp_dir!()) |> Enum.sort() == before
  end

  test "scan_text joins SKILL.md and small text files, skipping binaries" do
    text =
      SkillArchive.scan_text(
        zip([{"SKILL.md", @skill}, {"notes.md", "extra note"}, {"logo.png", <<137, 80, 78, 71>>}])
      )

    assert text =~ "Weekly report"
    assert text =~ "extra note"
    refute text =~ "PNG"
  end
end
