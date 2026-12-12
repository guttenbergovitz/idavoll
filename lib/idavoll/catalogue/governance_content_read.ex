defmodule Idavoll.Catalogue.GovernanceContentRead do
  @moduledoc """
  One time a governance administrator actually read an asset's content under a grant: the
  content shown on the governance page, or a file downloaded (bead idavoll-2be.26). The grant
  says that access was opened and why; these rows say what was done with it. Append-only.
  """
  use Ash.Resource,
    domain: Idavoll.Catalogue.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table("governance_content_reads")
    repo(Idavoll.Repo)

    references do
      reference(:access, on_delete: :restrict)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:admin_id, :uuid, allow_nil?: false, public?: true)

    attribute :kind, :atom do
      allow_nil?(false)
      public?(true)
      constraints(one_of: [:view, :download])
    end

    create_timestamp(:inserted_at)
  end

  relationships do
    belongs_to(:access, Idavoll.Catalogue.GovernanceAccess,
      allow_nil?: false,
      public?: true,
      attribute_writable?: true
    )
  end

  actions do
    defaults([:read])

    create :record do
      accept([:access_id, :kind])
      change(set_attribute(:admin_id, actor(:id)))
    end
  end

  policies do
    policy always() do
      authorize_if(actor_attribute_equals(:role, :governance_admin))
    end
  end
end
