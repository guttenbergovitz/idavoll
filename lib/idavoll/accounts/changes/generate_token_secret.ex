defmodule Idavoll.Accounts.Changes.GenerateTokenSecret do
  @moduledoc "Generates the token secret, stores its hash and expiry, and returns the secret once."
  use Ash.Resource.Change

  @prefix "idv_"

  @impl true
  def change(changeset, _opts, _context) do
    secret = @prefix <> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    days = Ash.Changeset.get_argument(changeset, :expires_in_days)

    changeset
    |> Ash.Changeset.force_change_attribute(:token_hash, hash(secret))
    |> Ash.Changeset.force_change_attribute(
      :expires_at,
      DateTime.add(DateTime.utc_now(), days, :day)
    )
    |> Ash.Changeset.after_action(fn _changeset, token ->
      {:ok, Ash.Resource.put_metadata(token, :secret, secret)}
    end)
  end

  def hash(secret), do: :crypto.hash(:sha256, secret)
end
