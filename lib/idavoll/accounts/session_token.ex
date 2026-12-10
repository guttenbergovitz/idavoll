defmodule Idavoll.Accounts.SessionToken do
  @moduledoc """
  Browser session token. The random token goes into the signed session cookie;
  only its SHA-256 is stored, so a database leak does not yield usable sessions (I13).
  """
  use Ecto.Schema
  import Ecto.Query

  @primary_key {:id, Ecto.UUID, autogenerate: [version: 7]}
  @foreign_key_type Ecto.UUID

  @validity_days 14
  @token_bytes 32

  schema "user_session_tokens" do
    field :token_hash, :binary
    field :expires_at, :utc_datetime_usec
    belongs_to :user, Idavoll.Accounts.User
    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @doc "Returns `{raw_token, struct}`. Store the struct, give the raw token to the session."
  def build(user) do
    token = :crypto.strong_rand_bytes(@token_bytes)
    expires_at = DateTime.add(DateTime.utc_now(), @validity_days, :day)
    {token, %__MODULE__{token_hash: hash(token), user_id: user.id, expires_at: expires_at}}
  end

  @doc "Query for the active user behind a raw session token that has not expired."
  def user_query(token) do
    from t in __MODULE__,
      join: u in assoc(t, :user),
      where: t.token_hash == ^hash(token) and t.expires_at > ^DateTime.utc_now(),
      where: u.status == :active,
      select: u
  end

  def by_token_query(token), do: from(t in __MODULE__, where: t.token_hash == ^hash(token))

  def by_user_query(user_id), do: from(t in __MODULE__, where: t.user_id == ^user_id)

  defp hash(token), do: :crypto.hash(:sha256, token)
end
