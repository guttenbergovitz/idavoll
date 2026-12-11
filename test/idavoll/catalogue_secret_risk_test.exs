defmodule Idavoll.CatalogueSecretRiskTest do
  use Idavoll.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue
  alias Idavoll.Catalogue.Errors.SecretRisk
  alias Idavoll.Repo

  @secret "AKIA" <> String.duplicate("Q7", 8)

  setup do
    owner = user_fixture()
    %{owner: owner, scope: scope_for(owner)}
  end

  defp params(attrs \\ %{}) do
    Map.merge(
      %{
        title: "Backup script",
        summary: "Copies the shared folder every night",
        asset_type: :script,
        registered_via: :snippet,
        source_kind: :inline_text,
        content: "echo hello",
        access_methods: [%{kind: :copy_content, label: "Copy"}]
      },
      attrs
    )
  end

  defp secret_risk(%Ash.Error.Invalid{errors: errors}),
    do: Enum.find(errors, &match?(%SecretRisk{}, &1))

  defp versions(asset_id) do
    Repo.all(
      from v in "assets_versions",
        where: v.version_source_id == type(^asset_id, :binary_id),
        order_by: v.version_inserted_at,
        select: %{changes: v.changes, details: v.details, action: v.version_action_name}
    )
  end

  describe "register" do
    test "fails with field and pattern names only, and stores nothing", %{scope: scope} do
      assert {:error, error} = Catalogue.register_asset(scope, params(%{content: @secret}))
      assert %SecretRisk{hits: [{:content, :aws_access_key_id}]} = secret_risk(error)
      refute Exception.message(error) =~ @secret
      assert {:ok, []} = Catalogue.list_my_assets(scope)
    end

    test "succeeds when confirmed and records names, never the value", %{scope: scope} do
      assert {:ok, asset} =
               Catalogue.register_asset(
                 scope,
                 params(%{content: @secret, confirm_secret_risk: true})
               )

      [version] = versions(asset.id)

      assert version.details == %{
               "secret_warning_confirmed" => [
                 %{"field" => "content", "pattern" => "aws_access_key_id"}
               ]
             }

      refute inspect(version.details) =~ @secret
    end

    test "checks text fields and prerequisites too", %{scope: scope} do
      assert {:error, error} =
               Catalogue.register_asset(
                 scope,
                 params(%{
                   usage_notes: "api_key: abcdefgh12345",
                   prerequisites: [%{kind: :other, description: "token = #{@secret}"}]
                 })
               )

      assert %SecretRisk{hits: hits} = secret_risk(error)
      assert {:usage_notes, :credential_assignment} in hits
      assert {:prerequisites, :credential_assignment} in hits
    end

    test "a clean registration records no warning", %{scope: scope} do
      assert {:ok, asset} = Catalogue.register_asset(scope, params())
      assert [%{details: details}] = versions(asset.id)
      refute is_map(details) and Map.has_key?(details, "secret_warning_confirmed")
    end
  end

  describe "edits" do
    setup %{scope: scope} do
      {:ok, asset} = Catalogue.register_asset(scope, params())
      {:ok, asset} = Catalogue.get_asset(scope, asset.id)
      %{asset: asset}
    end

    test "update_asset needs the flag", %{scope: scope, asset: asset} do
      assert {:error, error} =
               Catalogue.update_asset(scope, asset, %{usage_notes: "password = #{@secret}"})

      assert %SecretRisk{hits: hits} = secret_risk(error)
      assert {:usage_notes, :credential_assignment} in hits

      assert {:ok, _} =
               Catalogue.update_asset(scope, asset, %{
                 usage_notes: "password = #{@secret}",
                 confirm_secret_risk: true
               })

      [_create, update] = versions(asset.id)
      refute inspect(update.details) =~ @secret
      assert %{"secret_warning_confirmed" => [_ | _]} = update.details
    end

    test "a new revision needs the flag", %{scope: scope, asset: asset} do
      assert {:error, error} = Catalogue.replace_content(scope, asset, "k = #{@secret}")
      assert %SecretRisk{hits: [{:content, :aws_access_key_id}]} = secret_risk(error)

      assert {:ok, _} =
               Catalogue.replace_content(scope, asset, "k = #{@secret}",
                 confirm_secret_risk: true
               )
    end

    test "update_asset_and_content is all or nothing", %{scope: scope, asset: asset} do
      assert {:error, error} =
               Catalogue.update_asset_and_content(
                 scope,
                 asset,
                 %{summary: "A clean new summary"},
                 "k = #{@secret}"
               )

      assert secret_risk(error)
      {:ok, reloaded} = Catalogue.get_asset(scope, asset.id)
      assert reloaded.summary == asset.summary
    end

    test "unchanged old text does not warn again", %{scope: scope, asset: asset} do
      {:ok, asset} =
        Catalogue.update_asset(scope, asset, %{
          usage_notes: "api_key: abcdefgh12345",
          confirm_secret_risk: true
        })

      assert {:ok, _} = Catalogue.update_asset(scope, asset, %{title: "Backup script v2"})
    end
  end
end
