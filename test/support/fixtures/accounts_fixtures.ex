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
      oidc_subject: Map.get(attrs, :oidc_subject),
      oidc_issuer: Map.get(attrs, :oidc_issuer)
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

  @doc "A client that `user` has consented to, with one live refresh token. Returns the client."
  def connected_app_fixture(user, name \\ "Claude Desktop", scope \\ "read offline_access") do
    alias Idavoll.Accounts.{OAuthClient, OAuthConsent, OAuthRefreshToken}

    client =
      Ash.create!(
        OAuthClient,
        %{client_name: name, redirect_uris: ["http://127.0.0.1:1234/cb"]},
        action: :register,
        authorize?: false
      )

    Ash.create!(OAuthConsent, %{user_id: user.id, client_id: client.id, scope: scope},
      action: :grant,
      authorize?: false
    )

    Ash.create!(
      OAuthRefreshToken,
      %{
        id: Ash.UUIDv7.generate(),
        chain_id: Ash.UUIDv7.generate(),
        generation: 0,
        token_hash: Base.encode16(:crypto.strong_rand_bytes(16)),
        client_id: client.id,
        user_id: user.id,
        scope: scope,
        resource_uri: Idavoll.Oauth2Server.resource_url(),
        expires_at: DateTime.add(DateTime.utc_now(), 30, :day)
      },
      action: :issue,
      authorize?: false
    )

    client
  end
end
