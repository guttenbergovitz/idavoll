defmodule Idavoll.Accounts do
  @moduledoc """
  Facade for users, sessions, teams and memberships (domain model, section 1).

  Users and session tokens are plain Ecto. Teams and memberships are Ash resources in
  `Idavoll.Accounts.AshDomain`, always called with the scope's actor and paper trail
  metadata (ADR 0006). Web and MCP code calls this module, never `Repo` or Ash directly.
  """
  import Ecto.Query, only: [from: 2]
  require Ash.Query

  alias Idavoll.Accounts.{
    AccessToken,
    OAuthConsent,
    OAuthGuard,
    OAuthRefreshToken,
    Scope,
    SessionToken,
    Team,
    TeamMembership,
    User
  }

  alias Idavoll.Repo

  ## Users

  def get_user(id) when is_binary(id), do: Repo.get(User, id)

  def get_user_by_email(email) when is_binary(email),
    do: Repo.get_by(User, email: User.normalize_email(email))

  def list_users_by_ids(ids), do: Repo.all(from u in User, where: u.id in ^ids)

  ## Sessions

  @doc """
  Creates a session token for `user` and returns the raw token for the session cookie. Sessions
  that are expired or idle are deleted at the same time, so the table does not grow without
  bound and no job runner is needed yet (security review 0001, F6).
  """
  def create_session_token(%User{} = user) do
    Repo.delete_all(SessionToken.dead_query())
    {token, record} = SessionToken.build(user)
    Repo.insert!(record)
    token
  end

  @doc """
  Returns the active user behind a valid session token, or nil (threat model T6). A token that
  has not expired but was unused for the idle limit no longer works. Using it renews its idle
  timer.
  """
  def get_user_by_session_token(token) when is_binary(token) do
    with %User{} = user <- Repo.one(SessionToken.user_query(token)) do
      Repo.update_all(SessionToken.touch_query(token), [])
      user
    end
  end

  def get_user_by_session_token(_), do: nil

  def delete_session_token(token) when is_binary(token) do
    Repo.delete_all(SessionToken.by_token_query(token))
    :ok
  end

  def delete_session_token(_), do: :ok

  @doc "Ends every session of `user`, including open LiveViews (spec 0001, section 3)."
  def delete_all_session_tokens(%User{id: id} = user) do
    Repo.delete_all(SessionToken.by_user_query(id))
    disconnect_live_sessions(user)
  end

  @doc "Disables `user`, ends their sessions and disconnects their open LiveViews (threat model T6)."
  def disable_user(%User{} = user) do
    with {:ok, user} <- user |> Ecto.Changeset.change(status: :disabled) |> Repo.update() do
      :ok = delete_all_session_tokens(user)
      {:ok, user}
    end
  end

  @doc "Topic every LiveView of `user` listens on for a forced disconnect."
  def live_socket_id(%User{id: id}), do: "user_sessions:#{id}"

  # Same message Phoenix.Endpoint.broadcast/3 sends; LiveView sockets close on "disconnect".
  defp disconnect_live_sessions(user) do
    topic = live_socket_id(user)

    Phoenix.PubSub.broadcast(Idavoll.PubSub, topic, %Phoenix.Socket.Broadcast{
      topic: topic,
      event: "disconnect",
      payload: %{}
    })
  end

  ## Dev and test sign-in

  @doc """
  Refuses to run with the dev sign-in enabled in production (ADR 0003, threat model T8).
  Called at boot by `Idavoll.Application`.
  """
  def check_dev_sign_in!(env, enabled?) do
    if env == :prod and enabled? do
      raise "dev sign-in is enabled in :prod; remove :dev_sign_in from the production configuration"
    end

    :ok
  end

  def dev_sign_in_enabled?, do: Application.get_env(:idavoll, :dev_sign_in, false) == true

  @doc "Finds or creates a user by email. Only available when the dev sign-in is enabled."
  def dev_sign_in(email) do
    if dev_sign_in_enabled?() do
      email = User.normalize_email(email)

      case get_user_by_email(email) do
        %User{status: :active} = user -> {:ok, user}
        %User{} -> {:error, :account_disabled}
        nil -> create_user(%{email: email, display_name: display_name_from_email(email)})
      end
    else
      {:error, :dev_sign_in_disabled}
    end
  end

  ## OIDC

  @doc """
  Maps verified OIDC claims to a user (ADR 0003). Claims must already have passed signature
  and claim validation in `Idavoll.Accounts.OidcClient`.

  Matching is by provider subject (`sub`). The email claim is only trusted when the provider
  vouches for it: `email_verified: true`, or `trust_email: true` in the configuration for
  providers that issue only organisation-managed addresses and omit the claim. An email that is
  not vouched for cannot link an account, pass the domain allowlist, provision a new account or
  grant bootstrap administrator rights (security review 0001, F1).
  """
  def authenticate_oidc_claims(claims, config) when is_map(claims) do
    email = claims["email"] |> to_string() |> User.normalize_email()
    subject = claims["sub"]
    vouched? = claims["email_verified"] == true or Map.get(config, :trust_email, false) == true

    cond do
      not is_binary(subject) or subject == "" -> {:error, :missing_subject}
      email == "" -> {:error, :missing_email_claim}
      config.allowed_domains != [] and not vouched? -> {:error, :email_not_verified}
      not domain_allowed?(email, config.allowed_domains) -> {:error, :domain_not_allowed}
      true -> find_or_link_oidc_user(subject, email, claims, vouched?, config)
    end
  end

  defp find_or_link_oidc_user(subject, email, claims, vouched?, config) do
    issuer = issuer(config)

    case find_by_subject(issuer, subject) do
      %User{status: :active} = user -> adopt_issuer(user, issuer)
      %User{} -> {:error, :account_disabled}
      nil -> link_or_provision(get_user_by_email(email), subject, email, claims, vouched?, config)
    end
  end

  defp link_or_provision(%User{status: :disabled}, _subject, _email, _claims, _vouched?, _config),
    do: {:error, :account_disabled}

  defp link_or_provision(_user, _subject, _email, _claims, false, _config),
    do: {:error, :email_not_verified}

  defp link_or_provision(
         %User{oidc_subject: nil} = user,
         subject,
         _email,
         _claims,
         true,
         config
       ),
       do: user |> User.link_subject_changeset(subject, issuer(config)) |> Repo.update()

  defp link_or_provision(%User{}, _subject, _email, _claims, true, _config),
    do: {:error, :email_linked_to_other_subject}

  defp link_or_provision(nil, subject, email, claims, true, %{auto_provision: true} = config) do
    %{
      email: email,
      display_name: claims["name"] || display_name_from_email(email),
      oidc_subject: subject,
      oidc_issuer: issuer(config)
    }
    |> create_user()
    |> case do
      {:ok, user} -> {:ok, user}
      # Do not hand a changeset (with personal data) to callers that log the reason (F10).
      {:error, %Ecto.Changeset{}} -> {:error, :invalid_user_data}
    end
  end

  defp link_or_provision(nil, _subject, _email, _claims, true, _config),
    do: {:error, :account_not_found}

  # `sub` is unique only within one issuer (security review 0001, F14). A subject stored before
  # issuers were recorded counts as this issuer's and gets it written on first sign-in.
  defp find_by_subject(issuer, subject) do
    from(u in User,
      where: u.oidc_subject == ^subject and (u.oidc_issuer == ^issuer or is_nil(u.oidc_issuer)),
      order_by: [asc: is_nil(u.oidc_issuer)],
      limit: 1
    )
    |> Repo.one()
  end

  defp adopt_issuer(%User{oidc_issuer: nil} = user, issuer),
    do: user |> User.adopt_issuer_changeset(issuer) |> Repo.update()

  defp adopt_issuer(user, _issuer), do: {:ok, user}

  defp issuer(%{issuer: issuer}) when is_binary(issuer), do: String.trim_trailing(issuer, "/")

  defp domain_allowed?(_email, []), do: true

  defp domain_allowed?(email, allowed),
    do: email |> String.split("@") |> List.last() |> then(&(&1 in allowed))

  defp create_user(attrs) do
    role =
      if attrs.email in Application.get_env(:idavoll, :bootstrap_admins, []),
        do: :governance_admin,
        else: :member

    %User{role: role}
    |> User.create_changeset(attrs)
    |> Repo.insert()
  end

  defp display_name_from_email(email), do: email |> String.split("@") |> hd()

  ## Teams and memberships (Ash)

  @doc "All teams with their memberships, for any signed-in user."
  def list_teams(%Scope{} = scope) do
    Team
    |> Ash.Query.sort(name: :asc)
    |> Ash.Query.load(:memberships)
    |> Ash.read(Scope.ash_opts(scope))
  end

  def get_team(%Scope{} = scope, id) do
    Team
    |> Ash.Query.filter(id == ^id)
    |> Ash.Query.load(:memberships)
    |> Ash.read_one(Scope.ash_opts(scope))
  end

  @doc "Teams the scope's user belongs to."
  def list_my_teams(%Scope{user: %User{id: user_id}} = scope) do
    Team
    |> Ash.Query.filter(exists(memberships, user_id == ^user_id))
    |> Ash.Query.sort(name: :asc)
    |> Ash.read(Scope.ash_opts(scope))
  end

  def create_team_form(%Scope{} = scope),
    do: AshPhoenix.Form.for_create(Team, :create, Scope.ash_opts(scope) ++ [as: "team"])

  def create_team(%Scope{} = scope, attrs) do
    Team
    |> Ash.Changeset.for_create(:create, attrs, Scope.ash_opts(scope))
    |> Ash.create()
  end

  @doc "Adds the user with `email` to the team. Maintainers and governance administrators only."
  def add_member(%Scope{} = scope, team_id, email, role \\ :member) do
    case get_user_by_email(to_string(email)) do
      %User{id: user_id} ->
        TeamMembership
        |> Ash.Changeset.for_create(
          :add_member,
          %{team_id: team_id, user_id: user_id, role: role},
          Scope.ash_opts(scope)
        )
        |> Ash.create()

      nil ->
        {:error, :user_not_found}
    end
  end

  def change_member_role(%Scope{} = scope, %TeamMembership{} = membership, role) do
    membership
    |> Ash.Changeset.for_update(:change_role, %{role: role}, Scope.ash_opts(scope))
    |> Ash.update()
  end

  def remove_member(%Scope{} = scope, %TeamMembership{} = membership) do
    membership
    |> Ash.Changeset.for_destroy(:remove_member, %{}, Scope.ash_opts(scope))
    |> Ash.destroy()
  end

  ## Personal access tokens (ADR 0008)

  @doc "Issues a token. Returns `{:ok, token, secret}`; the secret is not stored and cannot be shown again."
  def issue_token(%Scope{} = scope, attrs) do
    AccessToken
    |> Ash.Changeset.for_create(:issue, attrs, Scope.ash_opts(scope))
    |> Ash.create()
    |> case do
      {:ok, token} -> {:ok, token, token.__metadata__.secret}
      error -> error
    end
  end

  def list_tokens(%Scope{} = scope),
    do: AccessToken |> Ash.Query.for_read(:mine, %{}, Scope.ash_opts(scope)) |> Ash.read()

  def revoke_token(%Scope{} = scope, %AccessToken{} = token) do
    token |> Ash.Changeset.for_update(:revoke, %{}, Scope.ash_opts(scope)) |> Ash.update()
  end

  @doc """
  Resolves a bearer secret to `{user, token}` when the token exists, is not revoked or expired,
  and its user is active (threat model T6, T10). Records when the token was last used.
  """
  def authenticate_token("idv_" <> _ = secret) do
    now = DateTime.utc_now()
    hash = Idavoll.Accounts.Changes.GenerateTokenSecret.hash(secret)

    query =
      from t in "access_tokens",
        join: u in User,
        on: u.id == t.user_id,
        where:
          t.token_hash == ^hash and is_nil(t.revoked_at) and t.expires_at > ^now and
            u.status == :active,
        select: {u, %{id: type(t.id, :binary_id), scopes: t.scopes}}

    case Repo.one(query) do
      {user, token} ->
        # Bookkeeping, not an audited change: skip the paper trail.
        Repo.query!("UPDATE access_tokens SET last_used_at = $1 WHERE id = $2", [
          now,
          Ecto.UUID.dump!(token.id)
        ])

        {:ok, user, %{token | scopes: Enum.map(token.scopes, &String.to_existing_atom/1)}}

      nil ->
        {:error, :invalid_token}
    end
  end

  def authenticate_token(_), do: {:error, :invalid_token}

  ## Connected apps (OAuth, ADR 0011)

  # The OAuth resources have no actor policies: every call below filters by the scope's own user
  # id and skips authorisation on purpose, so a person can only ever reach their own consents.

  @doc "The OAuth clients this person consented to, newest consent first."
  def list_connected_apps(%Scope{user: %User{id: user_id}}) do
    consents =
      OAuthConsent
      |> Ash.Query.filter(user_id == ^user_id)
      |> Ash.Query.sort(granted_at: :desc)
      |> Ash.Query.load(:client)
      |> Ash.read!(authorize?: false)

    last_refreshed =
      OAuthRefreshToken
      |> Ash.Query.filter(user_id == ^user_id)
      |> Ash.read!(authorize?: false)
      |> Enum.group_by(& &1.client_id, & &1.inserted_at)
      |> Map.new(fn {client_id, times} -> {client_id, Enum.max(times, DateTime)} end)

    Enum.map(consents, fn consent ->
      %{
        client_id: consent.client_id,
        client_name: consent.client.client_name,
        scope: consent.scope,
        granted_at: consent.granted_at,
        last_refreshed_at: last_refreshed[consent.client_id]
      }
    end)
  end

  def list_connected_apps(%Scope{}), do: []

  @doc """
  Removes this person's consent for the client, its unexchanged authorisation codes and their refresh tokens for it, serialised with token requests. An access
  token that was already issued stays valid until it expires (15 minutes).
  """
  def disconnect_app(%Scope{user: %User{id: user_id}}, client_id) when is_binary(client_id) do
    case Ecto.UUID.cast(client_id) do
      {:ok, client_id} -> do_disconnect(user_id, client_id)
      :error -> {:error, :not_found}
    end
  end

  def disconnect_app(%Scope{}, _client_id), do: {:error, :not_found}

  defp do_disconnect(user_id, client_id) do
    if OAuthGuard.consented?(user_id, client_id) do
      {:ok, :ok} = Repo.transaction(fn -> OAuthGuard.disconnect(user_id, client_id) end)
      :ok
    else
      {:error, :not_found}
    end
  end

  @doc """
  Resolves an OAuth access token (a JWT from `Idavoll.Oauth2Server`) to `{user, token}`: valid
  signature, issuer, audience and expiry, and a `sub` that is an active user (ADR 0011). The token
  carries the JWT id, the granted API scopes and the OAuth client id. Offline-access and unknown
  scopes are not API scopes and are dropped.
  """
  def authenticate_access_token(jwt) when is_binary(jwt) do
    with {:ok, %{"sub" => sub} = claims} <-
           AshAuthentication.Oauth2Server.Jwt.verify(Idavoll.Oauth2Server, jwt),
         {:ok, id} <- Ecto.UUID.cast(sub),
         %User{status: :active} = user <- Repo.get(User, id) do
      scopes =
        claims
        |> Map.get("scope", "")
        |> String.split(" ", trim: true)
        |> Enum.flat_map(fn scope ->
          Enum.filter(Idavoll.Accounts.AccessToken.scopes(), &(Atom.to_string(&1) == scope))
        end)

      {:ok, user, %{id: claims["jti"], scopes: scopes, client_id: claims["client_id"]}}
    else
      _ -> {:error, :invalid_token}
    end
  end

  def authenticate_access_token(_), do: {:error, :invalid_token}

  @doc "Whether the scope's user may manage membership of `team` (UI hint; policies decide)."
  def can_manage_team?(%Scope{user: %User{role: :governance_admin}}, _team), do: true

  def can_manage_team?(%Scope{user: %User{id: id}}, %Team{memberships: memberships})
      when is_list(memberships),
      do: Enum.any?(memberships, &(&1.user_id == id and &1.role == :maintainer))

  def can_manage_team?(_scope, _team), do: false
end
