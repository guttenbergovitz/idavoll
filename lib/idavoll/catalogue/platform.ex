defmodule Idavoll.Catalogue.Platform do
  @moduledoc """
  A platform an asset lives on or is built with (spec 0011, ADR 0012). Governance administrators
  decide its status; the status is advisory, except `block_registration`, which stops new
  registrations and edits that move an asset onto the platform. Business actions only.
  """
  use Ash.Resource,
    domain: Idavoll.Catalogue.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshPaperTrail.Resource]

  use Idavoll.Audit.Paper

  @statuses [:allowed, :tolerated, :review, :prohibited]

  def statuses, do: @statuses

  postgres do
    table("platforms")
    repo(Idavoll.Repo)
  end

  attributes do
    uuid_v7_primary_key(:id)

    attribute :key, :string do
      allow_nil?(false)
      public?(true)
      constraints(match: ~r/\A[a-z0-9][a-z0-9-]{0,38}[a-z0-9]\z/)
    end

    attribute :name, :string do
      allow_nil?(false)
      public?(true)
      constraints(min_length: 2, max_length: 60, trim?: true)
    end

    attribute :status, :atom do
      allow_nil?(false)
      public?(true)
      default(:review)
      constraints(one_of: @statuses)
    end

    attribute :block_registration, :boolean do
      allow_nil?(false)
      public?(true)
      default(false)
    end

    attribute :builtin, :boolean, allow_nil?: false, default: false, public?: true
    attribute(:retired_at, :utc_datetime_usec, public?: true)

    timestamps()
  end

  identities do
    identity(:unique_key, [:key])
    identity(:unique_name, [:name])
  end

  actions do
    read :read do
      primary?(true)
    end

    create :add do
      accept([:name])
      change(Idavoll.Catalogue.Changes.KeyFromName)
    end

    update :set_status do
      accept([:status])
      require_atomic?(false)
      validate(absent(:retired_at), message: "platform is retired")
    end

    update :set_blocking do
      accept([:block_registration])
      require_atomic?(false)
    end

    update :retire do
      require_atomic?(false)
      accept([])
      validate(absent(:retired_at), message: "is already retired")

      validate(attribute_does_not_equal(:key, "other"),
        message: "the fallback platform cannot be retired"
      )

      change(set_attribute(:retired_at, &DateTime.utc_now/0))
    end
  end

  policies do
    # Every signed-in member needs the list to register an asset.
    policy action_type(:read) do
      authorize_if(actor_present())
    end

    policy action([:add, :set_status, :set_blocking, :retire]) do
      authorize_if(actor_attribute_equals(:role, :governance_admin))
    end
  end
end
