defmodule Idavoll.Accounts.TeamMembership do
  @moduledoc """
  Membership of a user in a team. Membership decides visibility, so only maintainers
  and governance administrators change it (threat model T5).
  `user_id` references the plain Ecto `users` table, so it is an attribute, not an Ash
  relationship; the foreign key is in the migration.
  """
  use Ash.Resource,
    domain: Idavoll.Accounts.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshPaperTrail.Resource]

  use Idavoll.Audit.Paper

  postgres do
    table("team_memberships")
    repo(Idavoll.Repo)

    references do
      reference(:team, on_delete: :delete)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)

    attribute :user_id, :uuid do
      allow_nil?(false)
      public?(true)
    end

    attribute :role, :atom do
      allow_nil?(false)
      public?(true)
      default(:member)
      constraints(one_of: [:member, :maintainer])
    end

    timestamps()
  end

  relationships do
    belongs_to :team, Idavoll.Accounts.Team do
      allow_nil?(false)
      public?(true)
    end
  end

  identities do
    identity(:unique_member, [:team_id, :user_id])
  end

  actions do
    defaults([:read])

    create :add_member do
      accept([:team_id, :user_id, :role])
    end

    update :change_role do
      accept([:role])
    end

    destroy :remove_member do
      primary?(true)
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if(actor_present())
    end

    policy action(:add_member) do
      authorize_if(actor_attribute_equals(:role, :governance_admin))
      authorize_if(Idavoll.Accounts.Checks.MaintainerOfTeam)
    end

    policy action([:change_role, :remove_member]) do
      authorize_if(actor_attribute_equals(:role, :governance_admin))
      authorize_if(expr(exists(team.memberships, user_id == ^actor(:id) and role == :maintainer)))
    end
  end
end
