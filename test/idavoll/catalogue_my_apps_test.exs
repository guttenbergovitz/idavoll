defmodule Idavoll.CatalogueMyAppsTest do
  use Idavoll.DataCase, async: true

  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue

  # Spec 0002.

  defp register(user, extra \\ %{}) do
    {:ok, asset} =
      Catalogue.register_asset(
        scope_for(user),
        Map.merge(
          %{
            title: "Weekly report script",
            summary: "Builds the Monday numbers",
            asset_type: :script,
            registered_via: :snippet,
            source_kind: :inline_text,
            content: "v1",
            prerequisites: [%{kind: :software, description: "Python 3.11"}]
          },
          extra
        )
      )

    asset
  end

  defp versions(asset_id) do
    Repo.all(
      from v in "assets_versions",
        where: v.version_source_id == type(^asset_id, :binary_id),
        order_by: v.version_inserted_at,
        select: v.version_action_name
    )
  end

  test "My Apps lists only the user's assets, newest first, including retired ones" do
    me = user_fixture()
    first = register(me, %{title: "First script"})
    second = register(me, %{title: "Second script"})
    _theirs = register(user_fixture())
    {:ok, _} = Catalogue.retire_asset(scope_for(me), first)

    assert {:ok, [a, b]} = Catalogue.list_my_assets(scope_for(me))
    assert [a.id, b.id] == [second.id, first.id]
    assert b.lifecycle == :retired
  end

  test "the owner edits details and prerequisites; each save writes one history row" do
    me = user_fixture()
    asset = register(me)

    assert {:ok, updated} =
             Catalogue.update_asset(scope_for(me), asset, %{
               title: "Weekly report builder",
               usage_notes: "Run on Mondays",
               prerequisites: [%{kind: :other, description: "Access to the finance drive"}]
             })

    assert updated.title == "Weekly report builder"
    {:ok, reloaded} = Catalogue.get_asset(scope_for(me), asset.id)
    assert Enum.map(reloaded.prerequisites, & &1.description) == ["Access to the finance drive"]
    assert versions(asset.id) == ["register", "update_details"]
  end

  test "new content becomes the next revision; earlier ones stay and cannot change" do
    me = user_fixture()
    asset = register(me)

    assert {:ok, _} = Catalogue.replace_content(scope_for(me), asset, "v2")
    {:ok, asset} = Catalogue.get_asset(scope_for(me), asset.id)
    assert {:ok, _} = Catalogue.replace_content(scope_for(me), asset, "v3")

    {:ok, asset} = Catalogue.get_asset(scope_for(me), asset.id)

    assert Enum.map(asset.revisions, &{&1.number, &1.content}) == [
             {3, "v3"},
             {2, "v2"},
             {1, "v1"}
           ]

    assert versions(asset.id) == ["register", "replace_content", "replace_content"]

    assert_raise Postgrex.Error, ~r/append-only/, fn ->
      Repo.query!("UPDATE asset_revisions SET content = 'x' WHERE number = 1")
    end
  end

  test "only pasted content has revisions" do
    me = user_fixture()

    link =
      register(me, %{
        registered_via: :external_reference,
        source_kind: :external_url,
        external_url: "https://app.example.com",
        content: nil
      })

    assert {:error, %Ash.Error.Invalid{}} =
             Catalogue.replace_content(scope_for(me), link, "sneaky")

    assert {:error, %Ash.Error.Invalid{}} =
             Catalogue.update_asset(scope_for(me), link, %{external_url: nil})
  end

  test "retiring hides from similar-asset hints but keeps the asset and blocks further edits" do
    me = user_fixture()
    asset = register(me)
    assert [_] = Catalogue.similar_assets(scope_for(me), "report")

    assert {:ok, %{lifecycle: :retired, retired_at: %DateTime{}}} =
             Catalogue.retire_asset(scope_for(me), asset)

    assert Catalogue.similar_assets(scope_for(me), "report") == []

    {:ok, retired} = Catalogue.get_asset(scope_for(me), asset.id)

    assert {:error, %Ash.Error.Invalid{}} =
             Catalogue.update_asset(scope_for(me), retired, %{title: "Back again"})

    assert {:error, %Ash.Error.Invalid{}} = Catalogue.retire_asset(scope_for(me), retired)
  end

  test "a non-owner cannot update, replace content or retire (S2)" do
    asset = register(user_fixture())
    other = scope_for(user_fixture())
    admin = scope_for(admin_fixture())

    for scope <- [other, admin] do
      assert {:error, %Ash.Error.Forbidden{}} =
               Catalogue.update_asset(scope, asset, %{title: "Hijacked"})

      assert {:error, %Ash.Error.Forbidden{}} = Catalogue.replace_content(scope, asset, "evil")
      assert {:error, %Ash.Error.Forbidden{}} = Catalogue.retire_asset(scope, asset)
    end

    assert {:ok, [same]} =
             Catalogue.list_my_assets(scope_for(Idavoll.Accounts.get_user(asset.owner_id)))

    assert same.title == "Weekly report script"
  end
end
