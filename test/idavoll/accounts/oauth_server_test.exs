defmodule Idavoll.Accounts.OAuthServerTest do
  use Idavoll.DataCase, async: true

  alias Idavoll.Accounts.{OAuthClient, OAuthUser}

  test "OAuthUser exposes only a read action" do
    assert [%{name: :read, type: :read}] = Ash.Resource.Info.actions(OAuthUser)
  end

  test "OAuthUser reads the existing users table" do
    user = Idavoll.AccountsFixtures.user_fixture()
    assert {:ok, found} = Ash.get(OAuthUser, user.id, authorize?: false)
    assert found.email == user.email
  end

  test "the server is configured for MCP with short-lived access tokens" do
    assert Idavoll.Oauth2Server.scopes() == ["read", "write", "manage", "offline_access"]
    assert Idavoll.Oauth2Server.access_token_lifetime() == 15 * 60
    assert Idavoll.Oauth2Server.refresh_token_lifetime() == 30 * 24 * 3600
    assert Idavoll.Oauth2Server.dcr_enabled?()
    refute Idavoll.Oauth2Server.cimd_enabled?()
    assert Idavoll.Oauth2Server.resource_url() =~ "/mcp"
    assert byte_size(Idavoll.Oauth2Server.signing_secret()) >= 32
  end

  test "a client can register itself" do
    assert {:ok, client} =
             Ash.create(
               OAuthClient,
               %{client_name: "Test app", redirect_uris: ["http://127.0.0.1:1234/cb"]},
               action: :register,
               authorize?: false
             )

    assert client.client_name == "Test app"
  end
end
