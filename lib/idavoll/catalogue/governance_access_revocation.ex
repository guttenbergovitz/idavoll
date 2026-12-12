defmodule Idavoll.Catalogue.GovernanceAccessRevocation do
  @moduledoc """
  Ends a governance content grant before it expires (bead idavoll-2be.26). Grants are append-only,
  so ending one is a new row rather than a change to the grant. Any governance administrator may
  end any grant, so a colleague can close access that was opened by mistake.
  """
  use Ash.Resource,
    domain: Idavoll.Catalogue.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table("governance_access_revocations")
    repo(Idavoll.Repo)

    references do
      reference(:access, on_delete: :restrict)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:revoked_by_id, :uuid, allow_nil?: false, public?: true)
    attribute(:channel, :string, allow_nil?: false, public?: true)
    create_timestamp(:inserted_at)
  end

  relationships do
    belongs_to(:access, Idavoll.Catalogue.GovernanceAccess,
      allow_nil?: false,
      public?: true,
      attribute_writable?: true
    )
  end

  identities do
    identity(:once_per_access, [:access_id])
  end

  actions do
    defaults([:read])

    create :revoke do
      accept([:access_id, :channel])
      change(set_attribute(:revoked_by_id, actor(:id)))
    end
  end

  policies do
    policy always() do
      authorize_if(actor_attribute_equals(:role, :governance_admin))
    end
  end
end
