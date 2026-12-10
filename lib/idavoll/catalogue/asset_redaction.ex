defmodule Idavoll.Catalogue.AssetRedaction do
  @moduledoc """
  Append-only audit record for redacting an exact secret from one asset (spec 0007).
  The secret itself is never persisted.
  """
  use Ash.Resource,
    domain: Idavoll.Catalogue.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table("asset_redactions")
    repo(Idavoll.Repo)

    references do
      reference(:asset, on_delete: :restrict)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:actor_id, :uuid, allow_nil?: false, public?: true)
    attribute(:channel, :string, allow_nil?: false, public?: true)
    attribute(:reason, :string, public?: true, constraints: [max_length: 500, trim?: false])
    attribute(:secret_sha256, :string, allow_nil?: false, public?: true)
    attribute(:replacements, :map, allow_nil?: false, public?: true)
    create_timestamp(:inserted_at)
  end

  relationships do
    belongs_to(:asset, Idavoll.Catalogue.Asset,
      allow_nil?: false,
      public?: true,
      attribute_writable?: true
    )
  end

  actions do
    read :read do
      primary?(true)
    end

    read :for_asset do
      argument(:asset_id, :uuid, allow_nil?: false)
      filter(expr(asset_id == ^arg(:asset_id)))
      prepare(build(sort: [inserted_at: :desc]))
    end

    create :record do
      accept([:asset_id, :channel, :reason, :secret_sha256, :replacements])
      change(set_attribute(:actor_id, actor(:id)))
    end
  end

  policies do
    policy always() do
      authorize_if(expr(asset.owner_id == ^actor(:id)))
      authorize_if(actor_attribute_equals(:role, :governance_admin))
    end
  end
end
