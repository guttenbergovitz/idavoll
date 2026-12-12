defmodule Idavoll.DevSeedsTest do
  # Changes application env, so not async.
  use Idavoll.DataCase, async: false

  import ExUnit.CaptureIO

  alias Idavoll.{Accounts, Catalogue, DevSeeds}

  setup do
    Application.put_env(:idavoll, :bootstrap_admins, [DevSeeds.admin_email()])
    on_exit(fn -> Application.put_env(:idavoll, :bootstrap_admins, []) end)
  end

  defp counts do
    admin = Accounts.get_user_by_email(DevSeeds.admin_email())
    scope = Idavoll.Accounts.Scope.for_user(admin)
    {:ok, teams} = Accounts.list_teams(scope)
    {:ok, assets} = Catalogue.list_governance_assets(scope)
    {length(teams), length(assets), teams |> Enum.map(&length(&1.memberships)) |> Enum.sum()}
  end

  test "seeding twice is stable, makes an admin and prints the token only once" do
    first = capture_io(fn -> DevSeeds.run() end)
    assert first =~ "idv_"
    before = counts()

    second = capture_io(fn -> DevSeeds.run() end)
    refute second =~ "idv_"
    assert counts() == before

    assert %{role: :governance_admin} = Accounts.get_user_by_email(DevSeeds.admin_email())
    assert {2, assets, 3} = before
    assert assets >= 6
  end

  test "the sample script runs on the user's own computer" do
    capture_io(fn -> DevSeeds.run() end)
    alice = Accounts.get_user_by_email("alice@idavoll.local")
    {:ok, mine} = Catalogue.list_my_assets(Idavoll.Accounts.Scope.for_user(alice))

    assert %{execution_environment: :user_machine} =
             Enum.find(mine, &(&1.title == "Weekly report script"))
  end

  test "refuses to run in production" do
    assert_raise RuntimeError, ~r/production/, fn -> DevSeeds.ensure_allowed!(:prod, "1") end

    assert_raise RuntimeError, ~r/IDAVOLL_ALLOW_SEEDS/, fn ->
      DevSeeds.ensure_allowed!(:test, nil)
    end

    assert :ok = DevSeeds.ensure_allowed!(:dev, nil)
    assert :ok = DevSeeds.ensure_allowed!(:test, "1")
  end
end
