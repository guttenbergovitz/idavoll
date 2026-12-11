defmodule Idavoll.Accounts.OAuthAuthorizationCode do
  @moduledoc "A single-use OAuth authorisation code (ten minutes), see ADR 0011."
  use Ash.Resource,
    domain: Idavoll.Accounts.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshAuthentication.Oauth2Server.AuthorizationCodeResource]

  postgres do
    table("oauth_authorization_codes")
    repo(Idavoll.Repo)

    references do
      reference(:user, on_delete: :delete)
      reference(:client, on_delete: :delete)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:redirect_uri, :string, allow_nil?: false, public?: true)
    attribute(:code_challenge, :string, allow_nil?: false, public?: true)
    attribute(:scope, :string, allow_nil?: false, public?: true)
    attribute(:resource_uri, :string, allow_nil?: false, public?: true)
    attribute(:expires_at, :utc_datetime_usec, allow_nil?: false, public?: true)
    attribute(:consumed_at, :utc_datetime_usec, public?: true)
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

  actions do
    defaults([:read, :destroy])

    create :create do
      accept([
        :client_id,
        :user_id,
        :redirect_uri,
        :code_challenge,
        :scope,
        :resource_uri,
        :expires_at
      ])
    end

    update :consume do
      accept([])

      validate absent(:consumed_at) do
        message("code already used")
      end

      change(atomic_update(:consumed_at, expr(now())))
    end
  end

  policies do
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if(always())
    end
  end
end
