defmodule Idavoll.Accounts.Team do
  @moduledoc "A group that assets can be shared with (domain model, section 3)."
  use Ash.Resource,
    domain: Idavoll.Accounts.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshPaperTrail.Resource]

  use Idavoll.Audit.Paper

  postgres do
    table("teams")
    repo(Idavoll.Repo)
  end

  attributes do
    uuid_v7_primary_key(:id)

    attribute :name, :string do
      allow_nil?(false)
      public?(true)
      constraints(min_length: 2, max_length: 100, trim?: true)
    end

    attribute :slug, :string do
      allow_nil?(false)
      public?(true)
    end

    timestamps()
  end

  relationships do
    has_many :memberships, Idavoll.Accounts.TeamMembership do
      public?(true)
    end
  end

  identities do
    identity(:unique_name, [:name])
    identity(:unique_slug, [:slug])
  end

  actions do
    defaults([:read])

    create :create do
      accept([:name])
      change(Idavoll.Accounts.Changes.Slugify)
    end

    update :rename do
      accept([:name])
      require_atomic?(false)
      change(Idavoll.Accounts.Changes.Slugify)
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if(actor_present())
    end

    policy action([:create, :rename]) do
      authorize_if(actor_attribute_equals(:role, :governance_admin))
    end
  end
end
