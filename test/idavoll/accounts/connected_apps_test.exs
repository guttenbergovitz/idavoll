defmodule Idavoll.Accounts.ConnectedAppsTest do
  use Idavoll.DataCase, async: true

  import Idavoll.AccountsFixtures

  alias Idavoll.Accounts

  test "lists only the apps this person consented to" do
    mine = user_fixture()
    other = user_fixture()
    client = connected_app_fixture(mine, "Claude Desktop")
    connected_app_fixture(other, "Someone else's app")

    assert [app] = Accounts.list_connected_apps(scope_for(mine))
    assert app.client_id == client.id
    assert app.client_name == "Claude Desktop"
    assert app.scope == "read offline_access"
    assert %DateTime{} = app.granted_at
    assert %DateTime{} = app.last_refreshed_at
  end

  test "an anonymous scope sees nothing" do
    assert Accounts.list_connected_apps(Idavoll.Accounts.Scope.anonymous()) == []
  end

  test "disconnecting removes the consent and revokes refresh tokens for this person only" do
    mine = user_fixture()
    other = user_fixture()
    client = connected_app_fixture(mine)

    Ash.create!(
      Idavoll.Accounts.OAuthConsent,
      %{user_id: other.id, client_id: client.id, scope: "read"},
      action: :grant,
      authorize?: false
    )

    assert :ok = Accounts.disconnect_app(scope_for(mine), client.id)

    assert Accounts.list_connected_apps(scope_for(mine)) == []
    assert [_] = Accounts.list_connected_apps(scope_for(other))

    [[revoked]] =
      Repo.query!(
        "SELECT count(*) FROM oauth_refresh_tokens WHERE user_id = $1 AND revoked_at IS NOT NULL",
        [Ecto.UUID.dump!(mine.id)]
      ).rows

    assert revoked == 1
  end

  test "disconnecting an app you never connected changes nothing" do
    mine = user_fixture()
    other = user_fixture()
    client = connected_app_fixture(other)

    assert {:error, :not_found} = Accounts.disconnect_app(scope_for(mine), client.id)
    assert [_] = Accounts.list_connected_apps(scope_for(other))

    [[revoked]] =
      Repo.query!("SELECT count(*) FROM oauth_refresh_tokens WHERE revoked_at IS NOT NULL").rows

    assert revoked == 0
  end
end
