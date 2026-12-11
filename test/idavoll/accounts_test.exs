defmodule Idavoll.AccountsTest do
  use Idavoll.DataCase, async: true

  import Idavoll.AccountsFixtures

  alias Idavoll.Accounts
  alias Idavoll.Accounts.{SessionToken, TeamMembership, User}

  describe "dev sign-in guard (S7)" do
    test "refuses to boot in :prod with the dev sign-in enabled" do
      assert_raise RuntimeError, ~r/dev sign-in is enabled in :prod/, fn ->
        Accounts.check_dev_sign_in!(:prod, true)
      end
    end

    test "allows prod without it and dev or test with it" do
      assert :ok = Accounts.check_dev_sign_in!(:prod, false)
      assert :ok = Accounts.check_dev_sign_in!(:dev, true)
      assert :ok = Accounts.check_dev_sign_in!(:test, true)
    end

    test "dev sign-in creates the user once and reuses it" do
      assert {:ok, %User{role: :member} = user} =
               Accounts.dev_sign_in("  New.Person@Example.com ")

      assert user.email == "new.person@example.com"
      assert {:ok, %User{id: id}} = Accounts.dev_sign_in("new.person@example.com")
      assert id == user.id
    end

    test "dev sign-in refuses disabled users" do
      user = user_fixture(status: :disabled)
      assert {:error, :account_disabled} = Accounts.dev_sign_in(user.email)
    end
  end

  describe "session tokens (S5, S9)" do
    test "stores only a hash and resolves the active user" do
      user = user_fixture()
      token = Accounts.create_session_token(user)

      [stored] = Repo.all(SessionToken)
      assert stored.token_hash == :crypto.hash(:sha256, token)
      refute stored.token_hash == token
      assert Accounts.get_user_by_session_token(token).id == user.id
    end

    test "a disabled user's session stops working" do
      user = user_fixture()
      token = Accounts.create_session_token(user)
      Repo.update!(Ecto.Changeset.change(user, status: :disabled))
      assert Accounts.get_user_by_session_token(token) == nil
    end

    test "an expired session stops working" do
      user = user_fixture()
      token = Accounts.create_session_token(user)

      Repo.update_all(SessionToken,
        set: [expires_at: DateTime.add(DateTime.utc_now(), -1, :second)]
      )

      assert Accounts.get_user_by_session_token(token) == nil
    end

    test "a session unused for the idle limit stops working, though it has not expired (review F6)" do
      user = user_fixture()
      token = Accounts.create_session_token(user)
      idle = SessionToken.idle_hours() * 3600 + 60

      Repo.update_all(SessionToken,
        set: [last_seen_at: DateTime.add(DateTime.utc_now(), -idle, :second)]
      )

      assert Accounts.get_user_by_session_token(token) == nil
    end

    test "using a session renews its idle timer, but not on every request (review F6)" do
      user = user_fixture()
      token = Accounts.create_session_token(user)
      recent = DateTime.add(DateTime.utc_now(), -60, :second)
      stale = DateTime.add(DateTime.utc_now(), -3600, :second)

      Repo.update_all(SessionToken, set: [last_seen_at: recent])
      assert Accounts.get_user_by_session_token(token).id == user.id
      assert Repo.one(SessionToken).last_seen_at == recent

      Repo.update_all(SessionToken, set: [last_seen_at: stale])
      assert Accounts.get_user_by_session_token(token).id == user.id
      assert DateTime.compare(Repo.one(SessionToken).last_seen_at, stale) == :gt
    end

    test "signing in deletes sessions that are expired or idle, and only those (review F6)" do
      old_user = user_fixture()
      expired = Accounts.create_session_token(old_user)
      idle = Accounts.create_session_token(old_user)
      live = Accounts.create_session_token(old_user)
      hash = &:crypto.hash(:sha256, &1)

      Repo.update_all(from(t in SessionToken, where: t.token_hash == ^hash.(expired)),
        set: [expires_at: DateTime.add(DateTime.utc_now(), -1, :second)]
      )

      Repo.update_all(from(t in SessionToken, where: t.token_hash == ^hash.(idle)),
        set: [last_seen_at: DateTime.add(DateTime.utc_now(), -13 * 3600, :second)]
      )

      _new = Accounts.create_session_token(user_fixture())

      assert Repo.aggregate(SessionToken, :count) == 2
      assert Accounts.get_user_by_session_token(live).id == old_user.id
    end

    test "deleting the token signs the session out" do
      token = user_fixture() |> Accounts.create_session_token()
      Accounts.delete_session_token(token)
      assert Accounts.get_user_by_session_token(token) == nil
    end
  end

  describe "OIDC claims to user" do
    @config %{issuer: "https://idp.example", allowed_domains: [], auto_provision: true}

    defp claims(extra),
      do: Map.merge(%{"sub" => "sub-1", "email" => "jan@corp.example", "name" => "Jan"}, extra)

    test "provisions a new user with the subject when the email is verified" do
      assert {:ok, user} =
               Accounts.authenticate_oidc_claims(claims(%{"email_verified" => true}), @config)

      assert user.oidc_subject == "sub-1"
      assert user.display_name == "Jan"
    end

    test "stores the issuer with the subject for new and linked users (review F14)" do
      assert {:ok, user} =
               Accounts.authenticate_oidc_claims(claims(%{"email_verified" => true}), @config)

      assert user.oidc_issuer == "https://idp.example"

      existing = user_fixture(email: "linked@corp.example")

      assert {:ok, linked} =
               Accounts.authenticate_oidc_claims(
                 claims(%{"sub" => "sub-2", "email" => existing.email, "email_verified" => true}),
                 %{@config | issuer: "https://idp.example/"}
               )

      assert linked.id == existing.id
      assert linked.oidc_issuer == "https://idp.example"
    end

    test "the same subject from another issuer is a different identity (review F14)" do
      user = user_fixture(oidc_subject: "sub-1", oidc_issuer: "https://old-idp.example")

      assert {:error, :email_linked_to_other_subject} =
               Accounts.authenticate_oidc_claims(
                 claims(%{"email" => user.email, "email_verified" => true}),
                 @config
               )

      assert {:ok, other} =
               Accounts.authenticate_oidc_claims(
                 claims(%{"email" => "new@corp.example", "email_verified" => true}),
                 @config
               )

      assert other.id != user.id
      assert Repo.get!(User, user.id).oidc_issuer == "https://old-idp.example"
    end

    test "a subject stored before issuers were recorded gets the issuer on sign-in (review F14)" do
      user = user_fixture(oidc_subject: "sub-1")
      assert user.oidc_issuer == nil

      assert {:ok, %User{id: id}} = Accounts.authenticate_oidc_claims(claims(%{}), @config)
      assert id == user.id
      assert Repo.get!(User, id).oidc_issuer == "https://idp.example"
    end

    test "matches an existing user by subject, even if the email changed" do
      user = user_fixture(oidc_subject: "sub-1")

      assert {:ok, %User{id: id}} =
               Accounts.authenticate_oidc_claims(
                 claims(%{"email" => "renamed@corp.example"}),
                 @config
               )

      assert id == user.id
    end

    test "links an existing account by email only when the email is verified" do
      user = user_fixture(email: "jan@corp.example")

      assert {:error, :email_not_verified} =
               Accounts.authenticate_oidc_claims(claims(%{}), @config)

      assert {:error, :email_not_verified} =
               Accounts.authenticate_oidc_claims(claims(%{"email_verified" => false}), @config)

      assert {:ok, linked} =
               Accounts.authenticate_oidc_claims(claims(%{"email_verified" => true}), @config)

      assert linked.id == user.id and linked.oidc_subject == "sub-1"
    end

    test "never moves an email that belongs to another subject" do
      user_fixture(email: "jan@corp.example", oidc_subject: "someone-else")

      assert {:error, :email_linked_to_other_subject} =
               Accounts.authenticate_oidc_claims(claims(%{"email_verified" => true}), @config)
    end

    test "enforces the domain allowlist, auto-provision setting and disabled accounts" do
      verified = claims(%{"email_verified" => true})

      assert {:error, :domain_not_allowed} =
               Accounts.authenticate_oidc_claims(verified, %{
                 @config
                 | allowed_domains: ["other.example"]
               })

      assert {:error, :account_not_found} =
               Accounts.authenticate_oidc_claims(verified, %{@config | auto_provision: false})

      user_fixture(oidc_subject: "sub-1", status: :disabled)
      assert {:error, :account_disabled} = Accounts.authenticate_oidc_claims(claims(%{}), @config)
    end

    test "trust_email accepts providers that omit email_verified" do
      assert {:ok, %User{}} =
               Accounts.authenticate_oidc_claims(
                 claims(%{}),
                 Map.put(@config, :trust_email, true)
               )
    end

    test "requires a subject" do
      assert {:error, :missing_subject} =
               Accounts.authenticate_oidc_claims(claims(%{"sub" => nil}), @config)
    end
  end

  describe "teams and memberships (S4, S17, S18)" do
    test "only governance administrators create teams" do
      member = user_fixture()

      assert {:error, %Ash.Error.Forbidden{}} =
               Accounts.create_team(scope_for(member), %{name: "Finance"})

      assert {:ok, team} =
               Accounts.create_team(scope_for(admin_fixture()), %{name: "Finance Ops"})

      assert team.slug == "finance-ops"
    end

    test "anonymous visitors cannot read teams" do
      team_fixture()

      assert {:error, %Ash.Error.Forbidden{}} =
               Accounts.list_teams(Idavoll.Accounts.Scope.anonymous())
    end

    test "a maintainer manages membership, a member cannot add anyone, including themselves" do
      admin = admin_fixture()
      team = team_fixture(admin)
      maintainer = user_fixture()
      member = user_fixture()
      outsider = user_fixture()

      assert {:ok, _} =
               Accounts.add_member(scope_for(admin), team.id, maintainer.email, :maintainer)

      assert {:ok, _} = Accounts.add_member(scope_for(maintainer), team.id, member.email)

      assert {:error, %Ash.Error.Forbidden{}} =
               Accounts.add_member(scope_for(member), team.id, outsider.email)

      assert {:error, %Ash.Error.Forbidden{}} =
               Accounts.add_member(scope_for(outsider), team.id, outsider.email)

      {:ok, team} = Accounts.get_team(scope_for(member), team.id)
      membership = Enum.find(team.memberships, &(&1.user_id == member.id))

      assert {:error, %Ash.Error.Forbidden{}} =
               Accounts.remove_member(scope_for(member), membership)

      assert :ok = Accounts.remove_member(scope_for(maintainer), membership)
    end

    test "a user cannot be added twice" do
      admin = admin_fixture()
      team = team_fixture(admin)
      user = user_fixture()
      assert {:ok, _} = Accounts.add_member(scope_for(admin), team.id, user.email)

      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.add_member(scope_for(admin), team.id, user.email)
    end

    test "every change writes one version row with actor and channel; a refused change writes none" do
      admin = admin_fixture()
      team = team_fixture(admin)
      user = user_fixture()

      assert [version] =
               Repo.all(
                 from v in "teams_versions",
                   select: %{
                     actor_id: v.actor_id,
                     channel: v.channel,
                     action: v.version_action_name
                   }
               )

      assert version.action == "create"
      assert version.channel == "web"
      assert Ecto.UUID.cast!(version.actor_id) == admin.id

      assert {:error, _} = Accounts.add_member(scope_for(user, :mcp), team.id, user.email)
      assert Repo.aggregate("team_memberships_versions", :count) == 0

      assert {:ok, _} = Accounts.add_member(scope_for(admin, :mcp), team.id, user.email)

      assert [%{channel: "mcp"}] =
               Repo.all(from v in "team_memberships_versions", select: %{channel: v.channel})
    end

    test "history survives member removal and cannot be edited or deleted" do
      admin = admin_fixture()
      team = team_fixture(admin)
      user = user_fixture()

      {:ok, %TeamMembership{} = membership} =
        Accounts.add_member(scope_for(admin), team.id, user.email)

      assert :ok = Accounts.remove_member(scope_for(admin), membership)

      assert Repo.aggregate("team_memberships_versions", :count) == 2

      assert_raise Postgrex.Error, ~r/append-only/, fn ->
        Repo.query!("UPDATE team_memberships_versions SET channel = 'forged'")
      end

      assert_raise Postgrex.Error, ~r/append-only/, fn ->
        Repo.query!("DELETE FROM teams_versions")
      end
    end
  end
end
