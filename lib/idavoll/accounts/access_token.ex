defmodule Idavoll.Accounts.AccessToken do
  @moduledoc """
  Personal access token for MCP and API clients (ADR 0003, ADR 0008). Only the SHA-256 of the
  secret is stored; the secret is returned once, in the `:secret` metadata of `issue` (I13).
  """
  use Ash.Resource,
    domain: Idavoll.Accounts.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshPaperTrail.Resource]

  use Idavoll.Audit.Paper, ignore: [:token_hash, :last_used_at]

  @scopes [:read, :write, :manage]
  def scopes, do: @scopes

  postgres do
    table("access_tokens")
    repo(Idavoll.Repo)
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:user_id, :uuid, allow_nil?: false, public?: true)

    attribute :name, :string do
      allow_nil?(false)
      public?(true)
      constraints(min_length: 2, max_length: 80, trim?: true)
    end

    attribute(:token_hash, :binary, allow_nil?: false, sensitive?: true)

    attribute :scopes, {:array, :atom} do
      allow_nil?(false)
      public?(true)
      constraints(items: [one_of: @scopes], min_length: 1)
    end

    attribute(:expires_at, :utc_datetime_usec, allow_nil?: false, public?: true)
    attribute(:last_used_at, :utc_datetime_usec, public?: true)
    attribute(:revoked_at, :utc_datetime_usec, public?: true)
    timestamps()
  end

  identities do
    identity(:unique_hash, [:token_hash])
  end

  actions do
    read :mine do
      filter(expr(user_id == ^actor(:id)))
      prepare(build(sort: [inserted_at: :desc]))
    end

    create :issue do
      accept([:name, :scopes])
      argument(:expires_in_days, :integer, default: 90, constraints: [min: 1, max: 365])
      change(set_attribute(:user_id, actor(:id)))
      change(Idavoll.Accounts.Changes.GenerateTokenSecret)
    end

    update :revoke do
      accept([])
      require_atomic?(false)
      validate(attribute_equals(:revoked_at, nil), message: "is already revoked")
      change(set_attribute(:revoked_at, &DateTime.utc_now/0))
    end
  end

  policies do
    policy action([:mine, :revoke]) do
      authorize_if(expr(user_id == ^actor(:id)))
    end

    policy action(:issue) do
      authorize_if(actor_attribute_equals(:status, :active))
    end
  end
end
