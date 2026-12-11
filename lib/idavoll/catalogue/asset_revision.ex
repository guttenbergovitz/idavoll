defmodule Idavoll.Catalogue.AssetRevision do
  @moduledoc """
  Immutable snapshot of internally stored content, the charter's AssetVersion (ADR 0006).
  Create-only; the database rejects updates outside the audited redaction (I7).
  """
  use Ash.Resource,
    domain: Idavoll.Catalogue.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table("asset_revisions")
    repo(Idavoll.Repo)

    references do
      reference(:asset, on_delete: :delete)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:number, :integer, allow_nil?: false, public?: true)

    # Empty for uploaded files: their bytes live in the one linked artifact (spec 0010).
    attribute(:content, :string,
      allow_nil?: true,
      public?: true,
      sensitive?: true,
      constraints: [trim?: false, allow_empty?: false]
    )

    attribute(:content_sha256, :string, allow_nil?: false, public?: true)
    attribute(:original_sha256, :string, public?: false)
    attribute(:declared_version, :string, public?: true, constraints: [max_length: 100])
    attribute(:created_by_id, :uuid, allow_nil?: false, public?: true)
    create_timestamp(:inserted_at)
  end

  relationships do
    belongs_to :asset, Idavoll.Catalogue.Asset,
      allow_nil?: false,
      public?: true,
      attribute_writable?: true

    has_one :artifact, Idavoll.Catalogue.AssetArtifact do
      public?(true)
      destination_attribute(:revision_id)
    end
  end

  identities do
    identity(:unique_number, [:asset_id, :number])
  end

  actions do
    defaults([:read])

    create :create do
      primary?(true)
      accept([:asset_id, :number, :content, :content_sha256, :declared_version, :created_by_id])

      change(fn changeset, _context ->
        case Ash.Changeset.get_attribute(changeset, :content) do
          content when is_binary(content) ->
            Ash.Changeset.force_change_attribute(
              changeset,
              :content_sha256,
              :crypto.hash(:sha256, content) |> Base.encode16(case: :lower)
            )

          _ ->
            changeset
        end
      end)
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if(accessing_from(Idavoll.Catalogue.Asset, :revisions))
    end
  end
end
