defmodule Idavoll.CatalogueGovernanceTest do
  use Idavoll.DataCase, async: true

  import Ecto.Query, only: [from: 2]
  import Idavoll.AccountsFixtures

  alias Idavoll.{Catalogue, Repo}

  # Spec 0006, ADR 0010.

  setup do
    owner = user_fixture()
    admin = admin_fixture()

    {:ok, asset} =
      Catalogue.register_asset(scope_for(owner), %{
        title: "Payroll helper script",
        summary: "Calculates the monthly payroll export",
        asset_type: :script,
        registered_via: :snippet,
        source_kind: :inline_text,
        content: "secret_value = 42",
        usage_notes: "Internal notes",
        access_methods: [%{kind: :copy_content, label: "Copy"}]
      })

    %{owner: owner, admin: admin, asset: asset}
  end

  describe "open_governance_access/3" do
    test "an admin opens a 15 minute grant with a reason", %{admin: admin, asset: asset} do
      assert {:ok, grant} =
               Catalogue.open_governance_access(
                 scope_for(admin),
                 asset.id,
                 "Security review ticket 123"
               )

      assert grant.admin_id == admin.id
      assert grant.asset_id == asset.id
      assert DateTime.diff(grant.expires_at, grant.inserted_at, :minute) in 14..15
    end

    test "a member cannot open one and no row is left (S18)", %{owner: owner, asset: asset} do
      assert {:error, _} =
               Catalogue.open_governance_access(
                 scope_for(owner),
                 asset.id,
                 "I would like to look"
               )

      assert Repo.aggregate("governance_accesses", :count) == 0
    end

    test "a short reason is rejected and leaves no row (S18)", %{admin: admin, asset: asset} do
      assert {:error, _} = Catalogue.open_governance_access(scope_for(admin), asset.id, "short")
      assert Repo.aggregate("governance_accesses", :count) == 0
    end

    test "the database rejects UPDATE and DELETE on grants (S17)", %{admin: admin, asset: asset} do
      {:ok, _} =
        Catalogue.open_governance_access(
          scope_for(admin),
          asset.id,
          "Security review ticket 123"
        )

      assert_raise Postgrex.Error, fn ->
        Repo.update_all(from(g in "governance_accesses", []), set: [reason: "edited by someone"])
      end

      assert_raise Postgrex.Error, fn -> Repo.delete_all(from(g in "governance_accesses", [])) end
    end
  end

  describe "governance index and metadata-only show (spec 0006, section 1)" do
    test "an admin sees all assets without content fields", %{admin: admin, asset: asset} do
      assert {:ok, assets} = Catalogue.list_governance_assets(scope_for(admin))
      assert [found] = Enum.filter(assets, &(&1.id == asset.id))
      assert found.title == asset.title
      refute is_binary(found.summary)
      refute is_binary(found.usage_notes)
      refute is_binary(found.external_url)
    end

    test "filters by visibility and lifecycle", %{admin: admin, owner: owner, asset: asset} do
      {:ok, shared_asset} =
        Catalogue.register_asset(scope_for(admin), %{
          title: "Shared governance script",
          summary: "A shared script for governance filtering",
          asset_type: :script,
          registered_via: :snippet,
          source_kind: :inline_text,
          content: "print('shared')",
          access_methods: [%{kind: :copy_content, label: "Copy"}]
        })

      team = team_fixture(admin, "Governance filtering")
      {:ok, _} = Idavoll.Accounts.add_member(scope_for(admin), team.id, admin.email)
      {:ok, shared_asset} = Catalogue.share(scope_for(admin), shared_asset, [team.id])
      {:ok, _} = Catalogue.retire_asset(scope_for(owner), asset)

      {:ok, retired} = Catalogue.list_governance_assets(scope_for(admin), %{lifecycle: :retired})
      {:ok, shared} = Catalogue.list_governance_assets(scope_for(admin), %{visibility: :teams})

      assert asset.id in Enum.map(retired, & &1.id)
      refute shared_asset.id in Enum.map(retired, & &1.id)
      assert shared_asset.id in Enum.map(shared, & &1.id)
      refute asset.id in Enum.map(shared, & &1.id)
    end

    test "governance show is metadata-only and members cannot use governance reads", %{
      admin: admin,
      owner: owner,
      asset: asset
    } do
      assert {:ok, found} = Catalogue.get_governance_asset(scope_for(admin), asset.id)
      assert found.id == asset.id
      refute is_binary(found.summary)
      refute is_binary(found.usage_notes)
      refute is_binary(found.external_url)
      assert {:error, :not_found} = Catalogue.get_governance_asset(scope_for(owner), asset.id)
      assert {:error, _} = Catalogue.list_governance_assets(scope_for(owner))
    end

    test "admins cannot read private assets through ordinary reads (S22)", %{
      admin: admin,
      asset: asset
    } do
      assert {:error, :not_found} = Catalogue.get_asset(scope_for(admin), asset.id)
      assert {:ok, []} = Catalogue.list_my_assets(scope_for(admin))
      assert {:ok, results} = Catalogue.search_marketplace(scope_for(admin))
      refute asset.id in Enum.map(results, & &1.id)
    end
  end

  describe "governance_content/2 (S22)" do
    test "denied without a grant, allowed with one, denied after expiry", %{
      admin: admin,
      asset: asset
    } do
      scope = scope_for(admin)
      assert {:error, :not_found} = Catalogue.governance_content(scope, asset.id)

      {:ok, grant} =
        Catalogue.open_governance_access(scope, asset.id, "Security review ticket 123")

      assert {:error, :not_found} = Catalogue.get_asset(scope, asset.id)
      assert {:ok, []} = Catalogue.list_my_assets(scope)
      assert {:ok, results} = Catalogue.search_marketplace(scope)
      refute asset.id in Enum.map(results, & &1.id)

      assert {:ok, full} = Catalogue.governance_content(scope, asset.id)
      assert [%{content: "secret_value = 42"}] = full.revisions
      assert full.usage_notes == "Internal notes"

      Repo.query!(
        "ALTER TABLE governance_accesses DISABLE TRIGGER governance_accesses_append_only"
      )

      Repo.query!(
        "UPDATE governance_accesses SET expires_at = now() - interval '1 minute', inserted_at = now() - interval '20 minutes' WHERE id = $1",
        [Ecto.UUID.dump!(grant.id)]
      )

      Repo.query!(
        "ALTER TABLE governance_accesses ENABLE TRIGGER governance_accesses_append_only"
      )

      assert {:error, :not_found} = Catalogue.governance_content(scope, asset.id)
    end

    test "another admin's grant does not help", %{admin: admin, asset: asset} do
      {:ok, _} =
        Catalogue.open_governance_access(
          scope_for(admin),
          asset.id,
          "Security review ticket 123"
        )

      other = admin_fixture()
      assert {:error, :not_found} = Catalogue.governance_content(scope_for(other), asset.id)
    end

    test "a member cannot read through the governance action", %{owner: owner, asset: asset} do
      assert {:error, :not_found} = Catalogue.governance_content(scope_for(owner), asset.id)
    end
  end

  describe "governance history and grant log (spec 0006, section 2)" do
    test "asset history exposes actions without content", %{
      admin: admin,
      owner: owner,
      asset: asset
    } do
      {:ok, _} = Catalogue.replace_content(scope_for(owner), asset, "secret_value = 43")
      assert {:ok, history} = Catalogue.asset_history(scope_for(admin), asset.id)
      assert Enum.any?(history, &(&1.action == "replace_content"))

      refute Enum.any?(history, &("content" in &1.changed_fields))

      refute inspect(history) =~ "secret_value"
    end

    test "asset history is forbidden for members", %{owner: owner, asset: asset} do
      assert {:error, :forbidden} = Catalogue.asset_history(scope_for(owner), asset.id)
    end

    test "governance access log is admin-only", %{admin: admin, owner: owner, asset: asset} do
      {:ok, grant} =
        Catalogue.open_governance_access(
          scope_for(admin),
          asset.id,
          "Security review ticket 123"
        )

      assert {:ok, [listed]} = Catalogue.list_governance_accesses(scope_for(admin), asset.id)
      assert listed.id == grant.id
      assert listed.reason == "Security review ticket 123"
      assert listed.admin_id == admin.id
      assert {:error, _} = Catalogue.list_governance_accesses(scope_for(owner), asset.id)
    end
  end

  test "asset history exposes changed field names but not sensitive values", %{
    admin: admin,
    owner: owner
  } do
    {:ok, external_asset} =
      Catalogue.register_asset(scope_for(owner), %{
        title: "Private expense portal",
        summary: "A portal with a sensitive URL",
        asset_type: :web_app,
        registered_via: :external_reference,
        source_kind: :external_url,
        external_url: "https://initial.example.com",
        usage_notes: "Initial usage notes",
        access_methods: [%{kind: :open_link, url: "https://initial.example.com"}]
      })

    sensitive_url = "https://confidential.example.net/private"
    sensitive_notes = "confidential usage notes not for audit output"

    {:ok, _} =
      Catalogue.update_asset(scope_for(owner), external_asset, %{
        external_url: sensitive_url,
        usage_notes: sensitive_notes
      })

    assert {:ok, history} = Catalogue.asset_history(scope_for(admin), external_asset.id)
    update = Enum.find(history, &(&1.action == "update_details"))
    assert update
    assert "external_url" in update.changed_fields
    assert "usage_notes" in update.changed_fields
    refute inspect(history) =~ sensitive_url
    refute inspect(history) =~ sensitive_notes
  end
end
