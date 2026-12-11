defmodule Idavoll.Catalogue.AssetArtifact do
  @moduledoc """
  The bytes and metadata of an uploaded file, one per revision (spec 0010, section 3).
  Written only by `Idavoll.Catalogue.ArtifactStorage.Postgres` inside the revision's
  transaction, with query logging off, so it has no create action. The bytes are never selected by default and never reach a version table.
  """
  use Ash.Resource,
    domain: Idavoll.Catalogue.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table("asset_artifacts")
    repo(Idavoll.Repo)

    references do
      reference(:revision, on_delete: :delete)
      reference(:asset, on_delete: :delete)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:filename, :string, allow_nil?: false, public?: true)
    attribute(:media_type, :string, allow_nil?: false, public?: true)
    attribute(:size_bytes, :integer, allow_nil?: false, public?: true)
    attribute(:sha256, :binary, allow_nil?: false, public?: true)

    attribute :data, :binary do
      allow_nil?(false)
      public?(true)
      sensitive?(true)
      select_by_default?(false)
    end

    create_timestamp(:inserted_at)
  end

  relationships do
    belongs_to :revision, Idavoll.Catalogue.AssetRevision,
      allow_nil?: false,
      public?: true,
      attribute_writable?: true

    belongs_to :asset, Idavoll.Catalogue.Asset,
      allow_nil?: false,
      public?: true,
      attribute_writable?: true
  end

  identities do
    identity(:one_per_revision, [:revision_id])
  end

  actions do
    defaults([:read])
  end

  policies do
    policy action_type(:read) do
      authorize_if(accessing_from(Idavoll.Catalogue.AssetRevision, :artifact))
    end
  end
end
