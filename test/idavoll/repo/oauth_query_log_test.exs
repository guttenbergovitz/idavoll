defmodule Idavoll.Repo.OauthQueryLogTest do
  # Lowers the global log level for a moment.
  use Idavoll.DataCase, async: false

  import ExUnit.CaptureLog
  import Idavoll.AccountsFixtures

  # Bead idavoll-2be.31: with debug query logging on, OAuth rows never reach the log.
  test "creating an OAuth client and consent logs other queries but none on OAuth tables" do
    user = user_fixture()

    %{level: level} = :logger.get_primary_config()
    :logger.set_primary_config(:level, :debug)
    on_exit(fn -> :logger.set_primary_config(:level, level) end)

    log =
      capture_log([level: :debug], fn ->
        connected_app_fixture(user, "Claude Desktop")
        Idavoll.Repo.get!(Idavoll.Accounts.User, user.id)
      end)

    :logger.set_primary_config(:level, level)

    assert log =~ "QUERY OK source=\"users\""
    refute log =~ "oauth_"
  end
end
