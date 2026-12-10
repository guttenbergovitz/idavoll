defmodule Idavoll.AccountsFixtures do
  @moduledoc "Test helpers for users, scopes and teams."
  alias Idavoll.Accounts
  alias Idavoll.Accounts.{Scope, User}
  alias Idavoll.Repo

  def unique_email, do: "user#{System.unique_integer([:positive])}@example.com"

  def user_fixture(attrs \\ %{}) do
    attrs = Map.new(attrs)
    role = Map.get(attrs, :role, :member)
    status = Map.get(attrs, :status, :active)

    %User{role: role, status: status}
    |> User.create_changeset(%{
      email: Map.get(attrs, :email, unique_email()),
      display_name: Map.get(attrs, :display_name, "Test User"),
      oidc_subject: Map.get(attrs, :oidc_subject)
    })
    |> Repo.insert!()
  end

  def admin_fixture(attrs \\ %{}),
    do: user_fixture(Map.put(Map.new(attrs), :role, :governance_admin))

  def scope_for(user, channel \\ :web), do: Scope.for_user(user, channel, "test-request")

  def team_fixture(admin \\ admin_fixture(), name \\ "Team #{System.unique_integer([:positive])}") do
    {:ok, team} = Accounts.create_team(scope_for(admin), %{name: name})
    team
  end
end
