defmodule Idavoll.Accounts.OAuthGuard do
  @moduledoc """
  Checks around the OAuth token endpoint that the protocol package does not make (ADR 0011):
  redirect URIs, per-grant serialisation, consent re-checks and refresh tokens that were not
  asked for. Used by the OAuth plugs and by `Idavoll.Accounts.disconnect_app/2`.
  """
  require Ash.Query

  alias Idavoll.Accounts.{
    OAuthAuthorizationCode,
    OAuthClient,
    OAuthConsent,
    OAuthRefreshToken
  }

  alias Idavoll.Repo

  @doc """
  A redirect URI is safe to register or present when it is an https URL, or http on a loopback
  host, with a host, and without userinfo, fragment, backslash, whitespace or control characters.
  Browsers and URI parsers disagree about those, which makes a "same host" comparison unsafe.
  """
  def valid_redirect_uri?(uri) when is_binary(uri) do
    with false <- String.match?(uri, ~r/[\x00-\x20\x7f\\#]/u),
         %URI{scheme: scheme, host: host, userinfo: nil, fragment: nil} when is_binary(host) <-
           URI.parse(uri) do
      scheme == "https" or
        (scheme == "http" and host in ["127.0.0.1", "[::1]", "::1", "localhost"])
    else
      _ -> false
    end
  end

  def valid_redirect_uri?(_uri), do: false

  @doc """
  The redirect URI a request will use: the presented one when it equals a registered URI exactly
  (port included), the only registered one when none is presented. Anything else is an error.
  """
  def resolve_redirect_uri(client_id, presented) do
    with {:ok, id} <- Ecto.UUID.cast(client_id),
         {:ok, %OAuthClient{redirect_uris: registered}} <-
           Ash.get(OAuthClient, id, authorize?: false),
         {:ok, uri} <- pick_redirect(registered, presented),
         true <- valid_redirect_uri?(uri) do
      {:ok, uri}
    else
      _ -> :error
    end
  end

  defp pick_redirect([only], nil), do: {:ok, only}
  defp pick_redirect(registered, uri) when is_binary(uri), do: member(registered, uri)
  defp pick_redirect(_registered, _uri), do: :error

  defp member(registered, uri), do: if(uri in registered, do: {:ok, uri}, else: :error)

  # A failed server-side step after a rotation must not burn the old token, so it rolls back.
  @rollback_on [:refresh_create_failed, :server_error]

  @doc """
  Runs `fun` in a transaction that holds this person's OAuth lock. Token requests, revocation,
  consent and disconnect all take it, so they never interleave. A server error rolls back; any
  other result, including a protocol error, commits (reuse detection must keep its revocation).
  Returns the result of `fun` only after the commit.
  """
  def serialised(user_id, fun) do
    Repo.transaction(fn ->
      lock(user_id)

      case fun.() do
        {:error, reason} when reason in @rollback_on -> Repo.rollback(reason)
        result -> result
      end
    end)
    |> case do
      {:ok, result} -> result
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Takes the transaction-scoped lock for one person. Call inside a transaction."
  def lock(user_id) do
    Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", ["oauth:#{user_id}"])
    :ok
  end

  @doc "Whom a grant belongs to, found from the authorisation code or the presented refresh token."
  def owner(%{"grant_type" => "authorization_code", "code" => code}) when is_binary(code) do
    with {:ok, id} <- Ecto.UUID.cast(code),
         {:ok, %{user_id: user_id, client_id: client_id}} when not is_nil(user_id) <-
           Ash.get(OAuthAuthorizationCode, id, authorize?: false) do
      {:ok, user_id, client_id}
    else
      _ -> :error
    end
  end

  def owner(%{"grant_type" => "refresh_token", "refresh_token" => raw}),
    do: refresh_owner(raw)

  def owner(_params), do: :error

  @doc "Whom the refresh token `raw` belongs to."
  def refresh_owner(raw) when is_binary(raw) do
    case find_refresh(raw) do
      %{user_id: user_id, client_id: client_id} -> {:ok, user_id, client_id}
      _ -> :error
    end
  end

  def refresh_owner(_raw), do: :error

  @doc "True while the person's consent for the client exists."
  def consented?(user_id, client_id) do
    OAuthConsent
    |> Ash.Query.filter(user_id == ^user_id and client_id == ^client_id)
    |> Ash.exists?(authorize?: false)
  end

  @doc "True while the CURRENT consent covers every scope in `scope`."
  def consent_covers?(user_id, client_id, scope) do
    OAuthConsent
    |> Ash.Query.filter(user_id == ^user_id and client_id == ^client_id)
    |> Ash.read_one!(authorize?: false)
    |> case do
      %{scope: granted} ->
        MapSet.subset?(
          MapSet.new(String.split(scope, " ", trim: true)),
          MapSet.new(String.split(granted, " ", trim: true))
        )

      nil ->
        false
    end
  end

  @doc "The scope on an authorisation code, read before the exchange consumes it."
  def code_scope(code) do
    with {:ok, id} <- Ecto.UUID.cast(code),
         {:ok, %{scope: scope}} <- Ash.get(OAuthAuthorizationCode, id, authorize?: false) do
      scope
    else
      _ -> nil
    end
  end

  @doc "Removes an authorisation code that must not be exchanged any more."
  def drop_code(code) do
    with {:ok, id} <- Ecto.UUID.cast(code),
         {:ok, row} <- Ash.get(OAuthAuthorizationCode, id, authorize?: false) do
      Ash.destroy!(row, authorize?: false)
    end

    :ok
  end

  @doc "Revokes the whole family of the refresh token `raw`, which was issued without being asked for."
  def revoke_refresh_family(raw) do
    case find_refresh(raw) do
      %{chain_id: chain_id} ->
        OAuthRefreshToken
        |> Ash.Query.filter(chain_id == ^chain_id and is_nil(revoked_at))
        |> Ash.bulk_update!(:revoke, %{}, authorize?: false, strategy: :atomic)

        :ok

      _ ->
        :ok
    end
  end

  @doc "Ends the person's link with the client: consent, unexchanged codes and refresh tokens."
  def disconnect(user_id, client_id) do
    lock(user_id)

    OAuthRefreshToken
    |> Ash.Query.filter(user_id == ^user_id and client_id == ^client_id and is_nil(revoked_at))
    |> Ash.bulk_update!(:revoke, %{}, authorize?: false, strategy: :atomic)

    OAuthAuthorizationCode
    |> Ash.Query.filter(user_id == ^user_id and client_id == ^client_id)
    |> Ash.bulk_destroy!(:destroy, %{}, authorize?: false, strategy: :atomic)

    OAuthConsent
    |> Ash.Query.filter(user_id == ^user_id and client_id == ^client_id)
    |> Ash.bulk_destroy!(:destroy, %{}, authorize?: false, strategy: :atomic)

    :ok
  end

  defp find_refresh(raw) do
    hash = :crypto.hash(:sha256, raw) |> Base.encode16(case: :lower)

    OAuthRefreshToken
    |> Ash.Query.filter(token_hash == ^hash)
    |> Ash.read_one!(authorize?: false)
  end
end
