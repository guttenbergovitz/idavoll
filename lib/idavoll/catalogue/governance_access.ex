defmodule Idavoll.Catalogue.GovernanceAccess do
  @moduledoc """
  A governance admin's reasoned, time-boxed grant to read the content of an asset (spec 0006,
  ADR 0010). Each row is its own audit record, so there is no paper trail: the database rejects
  `UPDATE` and `DELETE` (invariant I7). Only the `open` action exists.
  """
  use Ash.Resource,
    domain: Idavoll.Catalogue.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @ttl_minutes 15

  postgres do
    table("governance_accesses")
    repo(Idavoll.Repo)

    references do
      reference(:asset, on_delete: :restrict)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)

    attribute :reason, :string do
      allow_nil?(false)
      public?(true)
      constraints(min_length: 10, max_length: 500, trim?: true)
    end

    attribute(:admin_id, :uuid, allow_nil?: false, public?: true)
    attribute(:channel, :string, allow_nil?: false, public?: true)
    attribute(:expires_at, :utc_datetime_usec, allow_nil?: false, public?: true)
    create_timestamp(:inserted_at)
  end

  relationships do
    belongs_to(:asset, Idavoll.Catalogue.Asset,
      allow_nil?: false,
      public?: true,
      attribute_writable?: true
    )

    has_one :revocation, Idavoll.Catalogue.GovernanceAccessRevocation do
      public?(true)
      destination_attribute(:access_id)
    end

    has_many :reads, Idavoll.Catalogue.GovernanceContentRead do
      public?(true)
      destination_attribute(:access_id)
      sort(inserted_at: :asc)
    end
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

    create :open do
      accept([:asset_id, :reason, :channel])
      change(set_attribute(:admin_id, actor(:id)))
      change(set_attribute(:expires_at, &Idavoll.Catalogue.GovernanceAccess.default_expiry/0))
    end
  end

  def default_expiry, do: DateTime.add(DateTime.utc_now(), @ttl_minutes, :minute)

  policies do
    policy always() do
      authorize_if(actor_attribute_equals(:role, :governance_admin))
    end
  end
end
