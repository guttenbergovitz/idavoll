defmodule Idavoll.Catalogue.PendingAction do
  @moduledoc """
  A consequential change an assistant asked for and the owner has not confirmed yet
  (spec 0005, section 3; charter review D3; threat model TM-D1). Sharing and retiring through
  MCP only create these; the owner confirms in a browser session.
  """
  use Ash.Resource,
    domain: Idavoll.Catalogue.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @actions [:share_with_teams, :retire]
  @ttl_hours 24

  postgres do
    table("pending_actions")
    repo(Idavoll.Repo)

    references do
      reference(:asset, on_delete: :delete)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:action, :atom, allow_nil?: false, public?: true, constraints: [one_of: @actions])
    attribute(:params, :map, allow_nil?: false, public?: true, default: %{})
    attribute(:requested_by_id, :uuid, allow_nil?: false, public?: true)
    attribute(:requested_via, :string, allow_nil?: false, public?: true)
    # The access token that asked, so the owner can tell assistants apart and revoke one.
    attribute(:token_id, :uuid, public?: true)

    # What the asset looked like when this was requested, so the owner confirms what they saw
    # and a later edit cancels the confirmation (bead idavoll-2be.22). `revision_number` is for
    # the message, `asset_digest` is what is compared.
    attribute(:revision_number, :integer, public?: true)
    attribute(:asset_digest, :string, public?: true)

    attribute :status, :atom do
      allow_nil?(false)
      public?(true)
      default(:pending)
      constraints(one_of: [:pending, :confirmed, :declined])
    end

    attribute(:expires_at, :utc_datetime_usec, allow_nil?: false, public?: true)
    attribute(:decided_at, :utc_datetime_usec, public?: true)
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

    read :open_for_asset do
      argument(:asset_id, :uuid, allow_nil?: false)
      filter(expr(asset_id == ^arg(:asset_id) and status == :pending and expires_at > now()))
      prepare(build(sort: [inserted_at: :desc]))
    end

    create :request do
      accept([
        :asset_id,
        :action,
        :params,
        :requested_via,
        :token_id,
        :revision_number,
        :asset_digest
      ])

      change(set_attribute(:requested_by_id, actor(:id)))

      change(set_attribute(:expires_at, &Idavoll.Catalogue.PendingAction.default_expiry/0))
    end

    update :decide do
      accept([])
      require_atomic?(false)
      argument(:status, :atom, allow_nil?: false, constraints: [one_of: [:confirmed, :declined]])
      validate(attribute_equals(:status, :pending), message: "was already decided")
      change(set_attribute(:status, arg(:status)))
      change(set_attribute(:decided_at, &DateTime.utc_now/0))
    end
  end

  def default_expiry, do: DateTime.add(DateTime.utc_now(), @ttl_hours, :hour)

  policies do
    # Only the asset owner requests, sees and decides (spec 0005, criterion 3).
    policy always() do
      authorize_if(expr(asset.owner_id == ^actor(:id)))
    end
  end
end
