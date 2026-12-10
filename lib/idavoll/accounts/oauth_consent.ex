defmodule Idavoll.Accounts.OAuthConsent do
  @moduledoc """
  What a person allowed a client to do, remembered per user and client (spec 0008, section 1.4).
  Removing it is how a person disconnects an app.
  """
  use Ash.Resource,
    domain: Idavoll.Accounts.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table("oauth_consents")
    repo(Idavoll.Repo)

    references do
      reference(:user, on_delete: :delete)
      reference(:client, on_delete: :delete)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:scope, :string, allow_nil?: false, public?: true)
    attribute(:granted_at, :utc_datetime_usec, allow_nil?: false, public?: true)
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
    identity(:by_user_client, [:user_id, :client_id])
  end

  actions do
    defaults([:read, :destroy])

    create :grant do
      upsert?(true)
      upsert_identity(:by_user_client)
      accept([:user_id, :client_id, :scope])
      change(set_attribute(:granted_at, &DateTime.utc_now/0))
    end
  end

  policies do
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if(always())
    end
  end
end
