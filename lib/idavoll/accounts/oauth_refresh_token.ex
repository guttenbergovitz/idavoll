defmodule Idavoll.Accounts.OAuthRefreshToken do
  @moduledoc """
  A rotating OAuth refresh token (30 days). Only a hash of the token is stored. A token that is
  presented twice revokes its whole chain (ADR 0011).
  """
  use Ash.Resource,
    domain: Idavoll.Accounts.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshAuthentication.Oauth2Server.RefreshTokenResource]

  postgres do
    table("oauth_refresh_tokens")
    repo(Idavoll.Repo)

    references do
      reference(:user, on_delete: :delete)
      reference(:client, on_delete: :delete)
    end
  end

  attributes do
    # Writable so the rotation can pre-allocate the id of the next token.
    attribute :id, :uuid_v7 do
      primary_key?(true)
      allow_nil?(false)
      default(&Ash.UUIDv7.generate/0)
      writable?(true)
      public?(true)
    end

    attribute(:token_hash, :string, allow_nil?: false, public?: true, sensitive?: true)
    attribute(:scope, :string, allow_nil?: false, public?: true)
    attribute(:resource_uri, :string, allow_nil?: false, public?: true)
    attribute(:expires_at, :utc_datetime_usec, allow_nil?: false, public?: true)
    attribute(:chain_id, :uuid_v7, allow_nil?: false, public?: true)
    attribute(:rotated_to_id, :uuid_v7, public?: true)
    attribute(:rotated_at, :utc_datetime_usec, public?: true)
    attribute(:revoked_at, :utc_datetime_usec, public?: true)

    attribute :generation, :integer do
      allow_nil?(false)
      default(0)
      public?(true)
    end

    create_timestamp(:inserted_at)
  end

  relationships do
    belongs_to :user, Idavoll.Accounts.OAuthUser do
      attribute_type(:uuid)
      allow_nil?(false)
      public?(true)
      attribute_writable?(true)
    end

    belongs_to :client, Idavoll.Accounts.OAuthClient do
      attribute_type(:uuid_v7)
      allow_nil?(false)
      public?(true)
      attribute_writable?(true)
    end
  end

  identities do
    identity(:by_token_hash, [:token_hash])
  end

  actions do
    defaults([:read, :destroy])

    create :issue do
      accept([
        :id,
        :chain_id,
        :generation,
        :token_hash,
        :client_id,
        :user_id,
        :scope,
        :resource_uri,
        :expires_at
      ])
    end

    update :rotate do
      argument(:rotated_to_id, :uuid_v7, allow_nil?: false)
      accept([])
      change(AshAuthentication.Oauth2Server.Changes.RotateRefreshToken)
    end

    update :revoke do
      accept([])
      change(atomic_update(:revoked_at, expr(now())))
    end
  end

  policies do
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if(always())
    end
  end
end
