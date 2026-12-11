defmodule Idavoll.CatalogueConnectorsTest do
  use Idavoll.DataCase, async: false

  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue
  alias Idavoll.Catalogue.Errors.SecretRisk

  @secret "AKIA" <> String.duplicate("Q7", 8)

  setup do
    owner = user_fixture()
    %{owner: owner, scope: scope_for(owner)}
  end

  defp params(attrs \\ %{}) do
    Map.merge(
      %{
        title: "Sales sheet connector",
        summary: "Lets an assistant read the shared sales sheet",
        asset_type: :mcp_server,
        registered_via: :web_form,
        source_kind: :none,
        endpoint_url: "https://tools.example.org/mcp",
        auth_method: :oauth,
        data_touched: "Reads the shared sales sheet. Cannot change anything."
      },
      attrs
    )
  end

  test "a connector keeps its address, sign-in method and data statement", %{scope: scope} do
    assert {:ok, asset} = Catalogue.register_asset(scope, params())
    assert asset.endpoint_url == "https://tools.example.org/mcp"
    assert asset.auth_method == :oauth
    assert asset.data_touched =~ "sales sheet"
  end

  test "each of the three is required for an MCP server", %{scope: scope} do
    for field <- [:endpoint_url, :auth_method, :data_touched] do
      assert {:error, %Ash.Error.Invalid{errors: errors}} =
               Catalogue.register_asset(scope, params(%{field => nil}))

      assert Enum.any?(errors, &(Map.get(&1, :field) == field)), "#{field} was not required"
    end

    assert Repo.aggregate("assets", :count) == 0
  end

  test "other types may leave them empty", %{scope: scope} do
    attrs =
      params(%{asset_type: :web_app, endpoint_url: nil, auth_method: nil, data_touched: nil})

    assert {:ok, _} = Catalogue.register_asset(scope, attrs)
  end

  test "the address must be http or https and carry no credentials", %{scope: scope} do
    for bad <- [
          "javascript:alert(1)",
          "ftp://tools.example.org/mcp",
          "tools.example.org/mcp",
          "https://user:pass@tools.example.org/mcp",
          "https://token@tools.example.org/mcp"
        ] do
      assert {:error, %Ash.Error.Invalid{errors: errors}} =
               Catalogue.register_asset(scope, params(%{endpoint_url: bad}))

      assert Enum.any?(errors, &(Map.get(&1, :field) == :endpoint_url)), bad
    end
  end

  test "an unknown sign-in method is refused", %{scope: scope} do
    assert {:error, %Ash.Error.Invalid{}} =
             Catalogue.register_asset(scope, params(%{auth_method: :magic}))
  end

  test "a credential in the data statement needs confirmation", %{scope: scope} do
    attrs = params(%{data_touched: "Uses key #{@secret} to read the sheet"})
    assert {:error, %Ash.Error.Invalid{errors: errors}} = Catalogue.register_asset(scope, attrs)
    assert Enum.any?(errors, &match?(%SecretRisk{hits: [{:data_touched, _} | _]}, &1))
    refute inspect(errors) =~ @secret
  end

  test "editing an MCP server keeps the three required", %{scope: scope} do
    {:ok, asset} = Catalogue.register_asset(scope, params())
    {:ok, asset} = Catalogue.get_asset(scope, asset.id)

    assert {:error, %Ash.Error.Invalid{}} =
             Catalogue.update_asset(scope, asset, %{data_touched: nil})

    assert {:ok, updated} = Catalogue.update_asset(scope, asset, %{auth_method: :token})
    assert updated.auth_method == :token
  end

  test "the database refuses a bad address or sign-in method", %{scope: scope} do
    {:ok, asset} = Catalogue.register_asset(scope, params())
    id = Ecto.UUID.dump!(asset.id)

    for {column, value, constraint} <- [
          {"endpoint_url", "ftp://x", "endpoint_url_must_be_http"},
          {"auth_method", "magic", "auth_method_must_be_known"}
        ] do
      error =
        assert_raise Postgrex.Error, fn ->
          Repo.query!("UPDATE assets SET #{column} = $1 WHERE id = $2", [value, id])
        end

      assert error.postgres.constraint == constraint
    end
  end
end
