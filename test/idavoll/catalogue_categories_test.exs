defmodule Idavoll.CatalogueCategoriesTest do
  use Idavoll.DataCase, async: true

  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue
  alias Idavoll.Catalogue.Errors.SecretRisk

  setup do
    owner = user_fixture()
    %{owner: owner, scope: scope_for(owner), admin: scope_for(admin_fixture())}
  end

  defp category(scope, key) do
    {:ok, category} = Catalogue.get_category_by_key(scope, key)
    category
  end

  defp register(scope, attrs \\ %{}) do
    Catalogue.register_asset(
      scope,
      Map.merge(
        %{
          title: "Invoice checker",
          summary: "Checks invoices against orders",
          asset_type: :web_app,
          registered_via: :web_form,
          source_kind: :none
        },
        attrs
      )
    )
  end

  describe "categories" do
    test "the built-in list is seeded", %{scope: scope} do
      {:ok, categories} = Catalogue.list_categories(scope)
      keys = Enum.map(categories, & &1.key)

      for key <- ~w(finance hr-and-people sales customer-service operations reporting-and-data
                    documents-and-writing engineering-and-it marketing legal-and-compliance other) do
        assert key in keys
      end

      assert Enum.all?(categories, & &1.builtin)
    end

    test "an asset without a category gets other", %{scope: scope} do
      {:ok, asset} = register(scope)
      assert asset.category_id == category(scope, "other").id
    end

    test "an asset keeps the category it was given", %{scope: scope} do
      {:ok, asset} = register(scope, %{category_id: category(scope, "finance").id})
      assert asset.category_id == category(scope, "finance").id
    end

    test "only administrators add and retire, and it is audited", %{scope: scope, admin: admin} do
      assert {:error, %Ash.Error.Forbidden{}} = Catalogue.add_category(scope, %{name: "Research"})
      assert {:ok, research} = Catalogue.add_category(admin, %{name: "Research"})
      assert research.key == "research"
      refute research.builtin
      assert {:error, %Ash.Error.Forbidden{}} = Catalogue.retire_category(scope, research)
      assert {:ok, _} = Catalogue.retire_category(admin, research)

      %{rows: [[count]]} =
        Repo.query!("SELECT count(*) FROM categories_versions WHERE version_source_id = $1", [
          Ecto.UUID.dump!(research.id)
        ])

      assert count == 2
    end

    test "the fallback cannot be retired", %{admin: admin} do
      assert {:error, %Ash.Error.Invalid{}} =
               Catalogue.retire_category(admin, category(admin, "other"))
    end

    test "a retired category cannot be chosen, but assets keep it", %{scope: scope, admin: admin} do
      {:ok, research} = Catalogue.add_category(admin, %{name: "Research"})
      {:ok, asset} = register(scope, %{category_id: research.id})
      {:ok, _} = Catalogue.retire_category(admin, research)

      assert {:error, %Ash.Error.Invalid{}} =
               register(scope, %{title: "Another one", category_id: research.id})

      {:ok, asset} = Catalogue.get_asset(scope, asset.id)
      assert {:ok, kept} = Catalogue.update_asset(scope, asset, %{summary: "Still in research"})
      assert kept.category_id == research.id

      assert {:ok, categories} = Catalogue.list_categories(scope)
      refute Enum.any?(categories, &(&1.id == research.id))
      assert {:ok, all} = Catalogue.list_categories(scope, include_retired: true)
      assert Enum.any?(all, &(&1.id == research.id))
    end

    test "category history is append-only", %{admin: admin} do
      {:ok, research} = Catalogue.add_category(admin, %{name: "Research"})

      assert_raise Postgrex.Error, fn ->
        Repo.query!("DELETE FROM categories_versions WHERE version_source_id = $1", [
          Ecto.UUID.dump!(research.id)
        ])
      end
    end
  end

  describe "tags" do
    test "tags are cleaned and duplicates dropped", %{scope: scope} do
      {:ok, asset} =
        register(scope, %{tags: [" Excel ", "excel", "Month End", "a/b!c", "--x--y"]})

      assert asset.tags == ["excel", "month-end", "abc", "x-y"]
    end

    test "at most ten tags, each 2 to 30 characters", %{scope: scope} do
      eleven = for i <- 1..11, do: "tag#{i}"
      assert {:error, %Ash.Error.Invalid{} = e1} = register(scope, %{tags: eleven})
      assert Exception.message(e1) =~ "at most 10"

      assert {:error, %Ash.Error.Invalid{} = e2} = register(scope, %{tags: ["x"]})
      assert Exception.message(e2) =~ "2 to 30"

      assert {:error, %Ash.Error.Invalid{}} =
               register(scope, %{tags: [String.duplicate("a", 31)]})

      assert {:ok, _} = register(scope, %{tags: for(i <- 1..10, do: "tag#{i}")})
    end

    test "the database refuses more than ten tags", %{scope: scope} do
      {:ok, asset} = register(scope)

      assert_raise Postgrex.Error, ~r/at_most_ten_tags/, fn ->
        Repo.query!("UPDATE assets SET tags = $1 WHERE id = $2", [
          for(i <- 1..11, do: "t#{i}"),
          Ecto.UUID.dump!(asset.id)
        ])
      end
    end

    test "editing replaces the tags", %{scope: scope} do
      {:ok, asset} = register(scope, %{tags: ["excel"]})
      {:ok, asset} = Catalogue.get_asset(scope, asset.id)
      assert {:ok, updated} = Catalogue.update_asset(scope, asset, %{tags: ["Power BI"]})
      assert updated.tags == ["power-bi"]
    end

    test "a credential in a tag needs confirmation", %{scope: scope} do
      secret = "AKIA" <> String.duplicate("Q7", 8)
      assert {:error, %Ash.Error.Invalid{errors: errors}} = register(scope, %{tags: [secret]})
      assert Enum.any?(errors, &match?(%SecretRisk{hits: [{:tags, _} | _]}, &1))
    end
  end

  describe "finding" do
    setup %{owner: owner, scope: scope} do
      admin = admin_fixture()
      team = team_fixture(admin)
      reader = user_fixture()
      {:ok, _} = Idavoll.Accounts.add_member(scope_for(admin), team.id, owner.email)
      {:ok, _} = Idavoll.Accounts.add_member(scope_for(admin), team.id, reader.email)

      share = fn attrs ->
        {:ok, asset} = register(scope, attrs)
        {:ok, asset} = Catalogue.share(scope, asset, [team.id])
        asset
      end

      finance = category(scope, "finance")

      %{
        reader: scope_for(reader),
        finance: finance,
        invoices:
          share.(%{
            title: "Invoice checker",
            category_id: finance.id,
            tags: ["excel", "invoices"]
          }),
        rota: share.(%{title: "Rota planner", tags: ["excel"]})
      }
    end

    test "the marketplace filters by category and tag", ctx do
      ids = fn filters ->
        {:ok, assets} = Catalogue.search_marketplace(ctx.reader, filters)
        assets |> Enum.map(& &1.id) |> Enum.sort()
      end

      assert ids.(%{category_id: ctx.finance.id}) == [ctx.invoices.id]
      assert ids.(%{tag: "Excel "}) == Enum.sort([ctx.invoices.id, ctx.rota.id])
      assert ids.(%{tag: "invoices", category_id: ctx.finance.id}) == [ctx.invoices.id]
      assert ids.(%{tag: "nothing-here"}) == []
    end

    test "tag suggestions come only from assets the person can see", ctx do
      {:ok, _} =
        register(scope_for(user_fixture()), %{title: "Private thing", tags: ["secret-project"]})

      assert Catalogue.known_tags(ctx.reader) == ["excel", "invoices"]
      refute "secret-project" in Catalogue.known_tags(ctx.reader)
    end

    test "the governance overview filters by category", %{finance: finance, invoices: invoices} do
      {:ok, assets} =
        Catalogue.list_governance_assets(scope_for(admin_fixture()), %{category_id: finance.id})

      assert Enum.map(assets, & &1.id) == [invoices.id]
      assert hd(assets).category.key == "finance"
    end
  end
end
