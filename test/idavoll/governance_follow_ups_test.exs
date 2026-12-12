defmodule Idavoll.GovernanceFollowUpsTest do
  # Bead idavoll-2be.26: ending grants early, logging reads, paging the overview.
  use Idavoll.DataCase, async: true

  import Idavoll.AccountsFixtures

  alias Idavoll.{Catalogue, Repo}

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
        access_methods: [%{kind: :copy_content, label: "Copy"}]
      })

    %{owner: owner, admin: scope_for(admin), asset: asset}
  end

  defp open!(scope, asset) do
    {:ok, grant} = Catalogue.open_governance_access(scope, asset.id, "Security review ticket 123")
    grant
  end

  describe "ending a grant early" do
    test "content is no longer readable once the grant is ended", %{admin: admin, asset: asset} do
      grant = open!(admin, asset)
      assert {:ok, _} = Catalogue.governance_content(admin, asset.id)

      assert {:ok, revocation} = Catalogue.revoke_governance_access(admin, grant.id)
      assert revocation.revoked_by_id == admin.user.id

      assert {:error, :not_found} = Catalogue.governance_content(admin, asset.id)
      assert Catalogue.active_governance_access(admin, asset.id) == nil
    end

    test "an ended grant cannot redact either, an open one can", %{admin: admin, asset: asset} do
      grant = open!(admin, asset)
      {:ok, _} = Catalogue.revoke_governance_access(admin, grant.id)

      assert {:error, _} =
               Catalogue.redact(admin, asset.id, "secret_value", "cleanup after review")

      assert ["secret_value = 42"] = contents(asset)

      _again = open!(admin, asset)

      assert {:ok, _} =
               Catalogue.redact(admin, asset.id, "secret_value", "cleanup after review")

      assert [content] = contents(asset)
      refute content =~ "secret_value"
    end

    defp contents(asset) do
      %{rows: rows} =
        Repo.query!("SELECT content FROM asset_revisions WHERE asset_id = $1", [
          Ecto.UUID.dump!(asset.id)
        ])

      List.flatten(rows)
    end

    test "another administrator may end it, a member may not, and only once", %{
      admin: admin,
      owner: owner,
      asset: asset
    } do
      grant = open!(admin, asset)

      assert {:error, %Ash.Error.Forbidden{}} =
               Catalogue.revoke_governance_access(scope_for(owner), grant.id)

      colleague = scope_for(admin_fixture())
      assert {:ok, _} = Catalogue.revoke_governance_access(colleague, grant.id)
      assert {:error, _} = Catalogue.revoke_governance_access(admin, grant.id)
    end

    test "a new grant works again after one was ended", %{admin: admin, asset: asset} do
      grant = open!(admin, asset)
      {:ok, _} = Catalogue.revoke_governance_access(admin, grant.id)
      _again = open!(admin, asset)
      assert {:ok, _} = Catalogue.governance_content(admin, asset.id)
    end

    test "the grant row itself stays unchanged and the revocation is append-only", %{
      admin: admin,
      asset: asset
    } do
      grant = open!(admin, asset)
      {:ok, revocation} = Catalogue.revoke_governance_access(admin, grant.id)

      %{rows: [[expires_at]]} =
        Repo.query!("SELECT expires_at FROM governance_accesses WHERE id = $1", [
          Ecto.UUID.dump!(grant.id)
        ])

      assert DateTime.compare(DateTime.from_naive!(expires_at, "Etc/UTC"), DateTime.utc_now()) ==
               :gt

      assert_raise Postgrex.Error, fn ->
        Repo.query!("DELETE FROM governance_access_revocations WHERE id = $1", [
          Ecto.UUID.dump!(revocation.id)
        ])
      end
    end
  end

  describe "the read log" do
    test "reads are recorded against the open grant and listed with it", %{
      admin: admin,
      asset: asset
    } do
      grant = open!(admin, asset)
      assert {:ok, _} = Catalogue.record_governance_read(admin, asset.id, :view)
      assert {:ok, _} = Catalogue.record_governance_read(admin, asset.id, :download)

      {:ok, [listed]} = Catalogue.list_governance_accesses(admin, asset.id)
      assert listed.id == grant.id
      assert Enum.map(listed.reads, & &1.kind) == [:view, :download]
      assert Enum.all?(listed.reads, &(&1.admin_id == admin.user.id))
    end

    test "without an open grant nothing is recorded", %{admin: admin, asset: asset} do
      assert {:error, :no_active_access} =
               Catalogue.record_governance_read(admin, asset.id, :view)

      grant = open!(admin, asset)
      {:ok, _} = Catalogue.revoke_governance_access(admin, grant.id)

      assert {:error, :no_active_access} =
               Catalogue.record_governance_read(admin, asset.id, :view)

      assert Repo.aggregate("governance_content_reads", :count) == 0
    end

    test "reads are append-only and of a known kind", %{admin: admin, asset: asset} do
      grant = open!(admin, asset)
      {:ok, read} = Catalogue.record_governance_read(admin, asset.id, :view)

      assert_raise Postgrex.Error, fn ->
        Repo.query!("UPDATE governance_content_reads SET kind = 'download' WHERE id = $1", [
          Ecto.UUID.dump!(read.id)
        ])
      end

      assert_raise Postgrex.Error, ~r/kind_must_be_known/, fn ->
        Repo.query!(
          "INSERT INTO governance_content_reads (access_id, admin_id, kind) VALUES ($1, $2, 'peek')",
          [Ecto.UUID.dump!(grant.id), Ecto.UUID.dump!(admin.user.id)]
        )
      end
    end
  end

  describe "paging the overview" do
    test "fifty assets a page, newest first, with totals", %{owner: owner, admin: admin} do
      for i <- 1..54 do
        {:ok, _} =
          Catalogue.register_asset(scope_for(owner), %{
            title: "Asset number #{i}",
            summary: "One of many",
            asset_type: :web_app,
            registered_via: :web_form,
            source_kind: :none
          })
      end

      assert {:ok, %{assets: first, page: 1, pages: 2, total: 55}} =
               Catalogue.page_governance_assets(admin, %{}, 1)

      assert length(first) == 50
      assert hd(first).title == "Asset number 54"

      assert {:ok, %{assets: second, page: 2}} = Catalogue.page_governance_assets(admin, %{}, 2)
      assert length(second) == 5
      assert MapSet.disjoint?(MapSet.new(first, & &1.id), MapSet.new(second, & &1.id))

      assert {:ok, %{page: 2}} = Catalogue.page_governance_assets(admin, %{}, 99)
      assert {:ok, %{page: 1}} = Catalogue.page_governance_assets(admin, %{}, 0)
    end

    test "filters apply to the count too", %{admin: admin} do
      assert {:ok, %{total: 0, pages: 1, assets: []}} =
               Catalogue.page_governance_assets(admin, %{lifecycle: :retired}, 1)
    end
  end
end
