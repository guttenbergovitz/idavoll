defmodule Idavoll.Accounts.OAuthClient do
  @moduledoc """
  A client that registered itself dynamically (RFC 7591), for example Claude Desktop (ADR 0011).
  Names and redirect URIs are untrusted input and are always rendered escaped.
  """
  use Ash.Resource,
    domain: Idavoll.Accounts.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshAuthentication.Oauth2Server.ClientResource]

  postgres do
    table("oauth_clients")
    repo(Idavoll.Repo)
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:client_name, :string, allow_nil?: false, public?: true)
    attribute(:redirect_uris, {:array, :string}, allow_nil?: false, public?: true)
    attribute(:grant_types, {:array, :string}, public?: true)
    attribute(:response_types, {:array, :string}, public?: true)
    attribute(:token_endpoint_auth_method, :string, public?: true)
    attribute(:scope, :string, public?: true)
    attribute(:cimd_url, :string, public?: true)
    attribute(:last_used_at, :utc_datetime_usec, public?: true)
    timestamps()
  end

  identities do
    identity(:by_cimd_url, [:cimd_url])
  end

  actions do
    defaults([:read, :destroy])

    create :register do
      accept([
        :client_name,
        :redirect_uris,
        :grant_types,
        :response_types,
        :token_endpoint_auth_method,
        :scope
      ])
    end

    create :register_cimd do
      upsert?(true)
      upsert_identity(:by_cimd_url)

      accept([
        :cimd_url,
        :client_name,
        :redirect_uris,
        :grant_types,
        :response_types,
        :token_endpoint_auth_method,
        :scope
      ])
    end
  end

  policies do
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if(always())
    end
  end
end
