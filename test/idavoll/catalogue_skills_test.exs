defmodule Idavoll.CatalogueSkillsTest do
  use Idavoll.DataCase, async: false

  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue
  alias Idavoll.Catalogue.Errors.SecretRisk

  @secret "AKIA" <> String.duplicate("Q7", 8)
  @skill "---\nname: weekly-report\ndescription: Builds the Monday numbers\n---\n# Steps\n"

  setup do
    owner = user_fixture()
    %{owner: owner, scope: scope_for(owner)}
  end

  defp zip(files) do
    entries = Enum.map(files, fn {name, data} -> {String.to_charlist(name), data} end)
    {:ok, {_, bytes}} = :zip.create(~c"s.zip", entries, [:memory])
    bytes
  end

  defp params(bytes, attrs \\ %{}) do
    Map.merge(
      %{
        title: "Weekly report skill",
        summary: "Builds the Monday numbers",
        asset_type: :skill,
        registered_via: :upload,
        source_kind: :stored_artifact,
        file: %{filename: "weekly.zip", data: bytes},
        access_methods: [%{kind: :download, label: "Download"}]
      },
      attrs
    )
  end

  test "agents are an asset type like any other", %{scope: scope} do
    assert {:ok, asset} =
             Catalogue.register_asset(scope, %{
               title: "Support agent",
               summary: "Answers first-line questions",
               asset_type: :agent,
               registered_via: :web_form,
               source_kind: :none
             })

    assert asset.asset_type == :agent
  end

  test "a valid skill zip is stored", %{scope: scope} do
    assert {:ok, asset} = Catalogue.register_asset(scope, params(zip([{"SKILL.md", @skill}])))
    assert asset.asset_type == :skill
    assert Repo.aggregate("asset_artifacts", :count) == 1
  end

  test "blank title and summary are filled from the front matter", %{scope: scope} do
    attrs = params(zip([{"SKILL.md", @skill}]), %{title: nil, summary: nil})
    assert {:ok, asset} = Catalogue.register_asset(scope, attrs)
    assert asset.title == "weekly-report"
    assert asset.summary == "Builds the Monday numbers"
  end

  test "typed title and summary win over the front matter", %{scope: scope} do
    assert {:ok, asset} = Catalogue.register_asset(scope, params(zip([{"SKILL.md", @skill}])))
    assert asset.title == "Weekly report skill"
  end

  test "a skill file that is not a zip is rejected", %{scope: scope} do
    attrs = params("# not a zip", %{file: %{filename: "SKILL.md", data: "# not a zip"}})
    assert {:error, %Ash.Error.Invalid{} = error} = Catalogue.register_asset(scope, attrs)
    assert Exception.message(error) =~ "zip"
    assert Repo.aggregate("assets", :count) == 0
  end

  test "an archive without SKILL.md or with bad front matter saves nothing", %{scope: scope} do
    for files <- [[{"README.md", "hi"}], [{"SKILL.md", "no front matter"}]] do
      assert {:error, %Ash.Error.Invalid{}} = Catalogue.register_asset(scope, params(zip(files)))
    end

    assert Repo.aggregate("assets", :count) == 0
    assert Repo.aggregate("asset_artifacts", :count) == 0
  end

  test "other asset types may still upload any zip", %{scope: scope} do
    attrs = params(zip([{"README.md", "hi"}]), %{asset_type: :document})
    assert {:ok, _} = Catalogue.register_asset(scope, attrs)
  end

  test "a credential in another text file of the archive needs confirmation", %{scope: scope} do
    bytes = zip([{"SKILL.md", @skill}, {"config.txt", "key = #{@secret}\n"}])

    assert {:error, %Ash.Error.Invalid{errors: errors}} =
             Catalogue.register_asset(scope, params(bytes))

    assert Enum.any?(errors, &match?(%SecretRisk{hits: [{:file, :aws_access_key_id} | _]}, &1))
    refute inspect(errors) =~ @secret

    assert {:ok, _} =
             Catalogue.register_asset(scope, Map.put(params(bytes), :confirm_secret_risk, true))
  end

  test "a new revision of a skill is validated too", %{scope: scope} do
    {:ok, asset} = Catalogue.register_asset(scope, params(zip([{"SKILL.md", @skill}])))
    {:ok, asset} = Catalogue.get_asset(scope, asset.id)

    bad = %{filename: "v2.zip", data: zip([{"README.md", "hi"}])}

    assert {:error, %Ash.Error.Invalid{}} =
             Catalogue.replace_content(scope, asset, nil, file: bad)

    good = %{filename: "v2.zip", data: zip([{"SKILL.md", @skill <> "More.\n"}])}
    assert {:ok, _} = Catalogue.replace_content(scope, asset, nil, file: good)
  end
end
