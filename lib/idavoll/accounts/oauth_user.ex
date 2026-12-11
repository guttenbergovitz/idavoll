defmodule Idavoll.Accounts.OAuthUser do
  @moduledoc """
  Read-only Ash view of the plain Ecto `users` table, so that the OAuth server package has the
  `user_resource` it expects (ADR 0011). It has a `read` action and nothing else. It must never
  gain write actions: users are created and changed only through `Idavoll.Accounts`.
  """
  use Ash.Resource,
    domain: Idavoll.Accounts.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table("users")
    repo(Idavoll.Repo)
    # The table belongs to the Ecto migrations.
    migrate?(false)
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:email, :string, public?: true)
    attribute(:display_name, :string, public?: true)
    attribute(:role, :atom, public?: true, constraints: [one_of: [:member, :governance_admin]])
    attribute(:status, :atom, public?: true, constraints: [one_of: [:active, :disabled]])
  end

  actions do
    defaults([:read])
  end

  policies do
    # Only the OAuth server itself reads this resource, through the package's own calls.
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if(always())
    end
  end
end
