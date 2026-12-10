defmodule Idavoll.Catalogue.Prerequisite do
  @moduledoc "What a viewer needs before they can use the asset (asset access model, section 3.2)."
  use Ash.Resource,
    domain: Idavoll.Catalogue.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @kinds [:account, :licence, :group, :network, :software, :other]
  def kinds, do: @kinds

  postgres do
    table("prerequisites")
    repo(Idavoll.Repo)

    references do
      reference(:asset, on_delete: :delete)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)

    attribute :kind, :atom do
      allow_nil?(false)
      public?(true)
      default(:other)
      constraints(one_of: @kinds)
    end

    attribute :description, :string do
      allow_nil?(false)
      public?(true)
      constraints(min_length: 2, max_length: 300, trim?: true)
    end

    timestamps()
  end

  relationships do
    belongs_to :asset, Idavoll.Catalogue.Asset, allow_nil?: false, public?: true
  end

  actions do
    defaults([:read])

    create :create do
      primary?(true)
      accept([:kind, :description])
    end

    update :update do
      primary?(true)
      accept([:kind, :description])
    end

    destroy :destroy do
      primary?(true)
    end
  end

  policies do
    policy always() do
      authorize_if(accessing_from(Idavoll.Catalogue.Asset, :prerequisites))
    end
  end
end
