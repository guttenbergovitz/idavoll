defmodule Idavoll.Catalogue.AssetShare do
  @moduledoc """
  An asset shared with a team (spec 0003). Rows are written only by the asset's
  `share_with_teams` and `make_private` actions, which record the change in the asset history.
  """
  use Ash.Resource,
    domain: Idavoll.Catalogue.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table("asset_shares")
    repo(Idavoll.Repo)

    references do
      reference(:asset, on_delete: :delete)
      reference(:team, on_delete: :delete)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:shared_by_id, :uuid, allow_nil?: false, public?: true)
    create_timestamp(:inserted_at)
  end

  relationships do
    belongs_to(:asset, Idavoll.Catalogue.Asset,
      allow_nil?: false,
      public?: true,
      attribute_writable?: true
    )

    belongs_to :team, Idavoll.Accounts.Team do
      allow_nil?(false)
      public?(true)
      attribute_writable?(true)
      domain(Idavoll.Accounts.AshDomain)
    end
  end

  identities do
    identity(:unique_share, [:asset_id, :team_id])
  end

  actions do
    defaults([:read, :destroy])

    create :create do
      primary?(true)
      accept([:asset_id, :team_id, :shared_by_id])
    end
  end

  policies do
    # Which teams an asset is shared with is not secret; the asset's own read policy decides
    # who can see the asset itself. Writes go only through the asset actions.
    policy action_type(:read) do
      authorize_if(actor_present())
    end
  end
end
