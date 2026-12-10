defmodule Idavoll.Catalogue.AccessMethod do
  @moduledoc "How a colleague gets in, in display order (asset access model, section 3.1)."
  use Ash.Resource,
    domain: Idavoll.Catalogue.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @kinds [
    :open_link,
    :copy_content,
    :download,
    :follow_instructions,
    :connect,
    :join_or_invite,
    :request_access
  ]
  def kinds, do: @kinds

  postgres do
    table("access_methods")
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
      constraints(one_of: @kinds)
    end

    attribute(:label, :string, public?: true, constraints: [max_length: 120, trim?: true])
    attribute(:url, :string, public?: true, constraints: [max_length: 2048, trim?: true])
    attribute(:instructions, :string, public?: true, constraints: [max_length: 4000, trim?: true])
    attribute(:position, :integer, public?: true, default: 0, allow_nil?: false)

    timestamps()
  end

  relationships do
    belongs_to :asset, Idavoll.Catalogue.Asset, allow_nil?: false, public?: true
  end

  actions do
    defaults([:read])

    create :create do
      primary?(true)
      accept([:kind, :label, :url, :instructions, :position])
      validate({Idavoll.Catalogue.Validations.HttpUrl, attribute: :url})
    end

    update :update do
      primary?(true)
      require_atomic?(false)
      accept([:kind, :label, :url, :instructions, :position])
      validate({Idavoll.Catalogue.Validations.HttpUrl, attribute: :url})
    end

    destroy :destroy do
      primary?(true)
    end
  end

  policies do
    # Only created and read through the asset, whose own policies decide.
    policy always() do
      authorize_if(accessing_from(Idavoll.Catalogue.Asset, :access_methods))
    end
  end
end
