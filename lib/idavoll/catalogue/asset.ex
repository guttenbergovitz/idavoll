defmodule Idavoll.Catalogue.Asset do
  @moduledoc """
  The canonical registered thing (domain model, section 3). Asset type, registration method,
  source representation and execution environment are independent attributes (ADR 0005).
  """
  use Ash.Resource,
    domain: Idavoll.Catalogue.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshPaperTrail.Resource]

  use Idavoll.Audit.Paper

  @asset_types [
    :web_app,
    :script,
    :snippet,
    :prompt,
    :skill,
    :agent,
    :llm_artifact,
    :bot,
    :mcp_server,
    :automation,
    :internal_api,
    :browser_extension,
    :dataset,
    :document,
    :other
  ]
  @registration_methods [:web_form, :snippet, :external_reference, :mcp, :upload]
  @execution_environments [
    :none,
    :external_web,
    :chat_platform,
    :workflow_platform,
    :user_machine,
    :other
  ]

  # Declared language of a pasted snippet; only a few are coloured on screen (spec 0012).
  @content_languages [
    :text,
    :elixir,
    :javascript,
    :html,
    :json,
    :bash,
    :python,
    :sql,
    :yaml,
    :markdown
  ]

  # How a connector or MCP server signs people in (spec 0011, section 3).
  @auth_methods [:none, :oauth, :token, :other]

  def asset_types, do: @asset_types
  def auth_methods, do: @auth_methods
  def content_languages, do: @content_languages
  def execution_environments, do: @execution_environments

  postgres do
    table("assets")
    repo(Idavoll.Repo)

    references do
      reference(:platform, on_delete: :restrict)
      reference(:category, on_delete: :restrict)
    end
  end

  attributes do
    uuid_v7_primary_key(:id)

    attribute :title, :string do
      allow_nil?(false)
      public?(true)
      constraints(min_length: 3, max_length: 120, trim?: true)
    end

    attribute :summary, :string do
      allow_nil?(false)
      public?(true)
      constraints(min_length: 3, max_length: 500, trim?: true)
    end

    attribute :asset_type, :atom do
      allow_nil?(false)
      public?(true)
      constraints(one_of: @asset_types)
    end

    attribute :registered_via, :atom do
      allow_nil?(false)
      public?(true)
      constraints(one_of: @registration_methods)
    end

    attribute :source_kind, :atom do
      allow_nil?(false)
      public?(true)
      constraints(one_of: [:none, :inline_text, :external_url, :stored_artifact])
    end

    attribute :content_language, :atom do
      allow_nil?(false)
      public?(true)
      default(:text)
      constraints(one_of: @content_languages)
    end

    # Free tags written by the owner, cleaned by NormaliseTags (spec 0014).
    attribute :tags, {:array, :string} do
      allow_nil?(false)
      public?(true)
      default([])
    end

    attribute :external_url, :string do
      public?(true)
      constraints(max_length: 2048, trim?: true)
    end

    attribute :execution_environment, :atom do
      allow_nil?(false)
      public?(true)
      default(:none)
      constraints(one_of: @execution_environments)
    end

    attribute :endpoint_url, :string do
      public?(true)
      constraints(max_length: 2048, trim?: true)
    end

    attribute :auth_method, :atom do
      public?(true)
      constraints(one_of: @auth_methods)
    end

    attribute :data_touched, :string do
      public?(true)
      constraints(max_length: 1000, trim?: true)
    end

    attribute :execution_notes, :string do
      public?(true)
      constraints(max_length: 1000, trim?: true)
    end

    attribute :usage_notes, :string do
      public?(true)
      constraints(max_length: 4000, trim?: true)
    end

    attribute :owner_id, :uuid do
      allow_nil?(false)
      public?(true)
    end

    attribute :visibility, :atom do
      allow_nil?(false)
      public?(true)
      default(:private)
      constraints(one_of: [:private, :teams])
    end

    attribute :lifecycle, :atom do
      allow_nil?(false)
      public?(true)
      default(:experimental)
      constraints(one_of: [:experimental, :retired])
    end

    attribute(:retired_at, :utc_datetime_usec, public?: true)

    timestamps()
  end

  relationships do
    belongs_to :category, Idavoll.Catalogue.Category do
      allow_nil?(false)
      public?(true)
      attribute_writable?(true)
    end

    belongs_to :platform, Idavoll.Catalogue.Platform do
      allow_nil?(false)
      public?(true)
      attribute_writable?(true)
    end

    has_many :revisions, Idavoll.Catalogue.AssetRevision do
      public?(true)
      sort(number: :desc)
    end

    has_many :access_methods, Idavoll.Catalogue.AccessMethod do
      public?(true)
      sort(position: :asc)
    end

    has_many :prerequisites, Idavoll.Catalogue.Prerequisite do
      public?(true)
    end

    has_many :shares, Idavoll.Catalogue.AssetShare do
      public?(true)
    end

    has_many :pending_actions, Idavoll.Catalogue.PendingAction do
      public?(true)
    end

    has_many :governance_accesses, Idavoll.Catalogue.GovernanceAccess do
      public?(false)
    end
  end

  actions do
    read :read do
      primary?(true)
    end

    create :register do
      accept([
        :title,
        :summary,
        :asset_type,
        :platform_id,
        :category_id,
        :tags,
        :content_language,
        :registered_via,
        :source_kind,
        :external_url,
        :execution_environment,
        :execution_notes,
        :usage_notes,
        :endpoint_url,
        :auth_method,
        :data_touched
      ])

      argument :content, :string do
        allow_nil?(true)
        sensitive?(true)
        constraints(trim?: false, allow_empty?: true)
      end

      argument :file, :map do
        allow_nil?(true)
        sensitive?(true)

        description(
          "Uploaded file as %{filename:, data:}; only with source kind stored_artifact."
        )
      end

      argument(:access_methods, {:array, :map}, default: [])
      argument(:prerequisites, {:array, :map}, default: [])

      argument :confirm_secret_risk, :boolean do
        default(false)
        allow_nil?(false)
        description("Save although the text looks like it contains a credential (spec 0009).")
      end

      argument :confirm_platform_risk, :boolean do
        default(false)
        allow_nil?(false)
        description("Save although the platform is prohibited (spec 0011).")
      end

      change(set_attribute(:owner_id, actor(:id)))
      change(Idavoll.Catalogue.Changes.ResolvePlatform)
      change(Idavoll.Catalogue.Changes.ResolveCategory)
      change(Idavoll.Catalogue.Changes.NormaliseTags)
      validate({Idavoll.Catalogue.Validations.HttpUrl, attribute: :external_url})
      validate({Idavoll.Catalogue.Validations.HttpUrl, attribute: :endpoint_url})
      validate(Idavoll.Catalogue.Validations.ConnectorDetails)
      validate(Idavoll.Catalogue.Validations.SourceMatchesData)
      change(manage_relationship(:access_methods, type: :create))
      change(manage_relationship(:prerequisites, type: :create))
      change(Idavoll.Catalogue.Changes.ValidateArtifact)
      change(Idavoll.Catalogue.Changes.ValidateSkill)
      change(Idavoll.Catalogue.Changes.ScanForSecrets)
      change(Idavoll.Catalogue.Changes.CreateFirstRevision)
    end

    read :my_assets do
      filter(expr(owner_id == ^actor(:id)))
      prepare(build(sort: [inserted_at: :desc]))
    end

    read :governance_index do
      prepare(
        build(
          select: [
            :id,
            :title,
            :asset_type,
            :platform_id,
            :category_id,
            :owner_id,
            :visibility,
            :lifecycle,
            :inserted_at,
            :updated_at,
            :retired_at
          ],
          sort: [inserted_at: :desc]
        )
      )
    end

    read :governance_show do
      argument(:id, :uuid, allow_nil?: false)
      get?(true)
      filter(expr(id == ^arg(:id)))

      prepare(
        build(
          select: [
            :id,
            :title,
            :asset_type,
            :platform_id,
            :category_id,
            :owner_id,
            :visibility,
            :lifecycle,
            :inserted_at,
            :updated_at,
            :retired_at
          ]
        )
      )
    end

    read :view_content_as_governance do
      argument(:id, :uuid, allow_nil?: false)
      get?(true)

      filter(
        expr(
          id == ^arg(:id) and
            exists(
              governance_accesses,
              admin_id == ^actor(:id) and expires_at > now() and not exists(revocation, true)
            )
        )
      )
    end

    update :update_details do
      require_atomic?(false)

      accept([
        :title,
        :summary,
        :asset_type,
        :platform_id,
        :category_id,
        :tags,
        :content_language,
        :external_url,
        :execution_environment,
        :execution_notes,
        :usage_notes,
        :endpoint_url,
        :auth_method,
        :data_touched
      ])

      argument(:access_methods, {:array, :map})
      argument(:prerequisites, {:array, :map})

      argument :confirm_secret_risk, :boolean do
        default(false)
        allow_nil?(false)
        description("Save although the text looks like it contains a credential (spec 0009).")
      end

      validate({Idavoll.Catalogue.Validations.HttpUrl, attribute: :external_url})
      validate({Idavoll.Catalogue.Validations.HttpUrl, attribute: :endpoint_url})
      validate(Idavoll.Catalogue.Validations.ConnectorDetails)
      validate(present(:external_url), where: [attribute_equals(:source_kind, :external_url)])

      validate(attribute_does_not_equal(:lifecycle, :retired),
        message: "retired assets cannot be edited"
      )

      argument :confirm_platform_risk, :boolean do
        default(false)
        allow_nil?(false)
        description("Save although the platform is prohibited (spec 0011).")
      end

      change(Idavoll.Catalogue.Changes.ResolvePlatform)
      change(Idavoll.Catalogue.Changes.ResolveCategory)
      change(Idavoll.Catalogue.Changes.NormaliseTags)
      change(manage_relationship(:access_methods, type: :direct_control))
      change(manage_relationship(:prerequisites, type: :direct_control))
      change(Idavoll.Catalogue.Changes.ScanForSecrets)
    end

    update :replace_content do
      require_atomic?(false)
      accept([])

      argument :content, :string do
        allow_nil?(true)
        sensitive?(true)
        constraints(trim?: false, allow_empty?: false, max_length: 65_536)
      end

      argument :file, :map do
        allow_nil?(true)
        sensitive?(true)
        description("Uploaded file as %{filename:, data:}; only for assets with stored files.")
      end

      argument :confirm_secret_risk, :boolean do
        default(false)
        allow_nil?(false)
        description("Save although the text looks like it contains a credential (spec 0009).")
      end

      validate(Idavoll.Catalogue.Validations.RevisionMatchesSource)

      validate(attribute_does_not_equal(:lifecycle, :retired),
        message: "retired assets cannot be edited"
      )

      change(Idavoll.Catalogue.Changes.ValidateArtifact)
      change(Idavoll.Catalogue.Changes.ValidateSkill)
      change(Idavoll.Catalogue.Changes.ScanForSecrets)
      change(Idavoll.Catalogue.Changes.CreateNextRevision)
    end

    update :share_with_teams do
      require_atomic?(false)
      accept([])
      argument(:team_ids, {:array, :uuid}, allow_nil?: false)

      validate(attribute_does_not_equal(:lifecycle, :retired),
        message: "retired assets cannot be shared"
      )

      change(Idavoll.Catalogue.Changes.SetShares)
    end

    update :make_private do
      require_atomic?(false)
      accept([])
      change({Idavoll.Catalogue.Changes.SetShares, private: true})
    end

    read :marketplace do
      argument(:query, :string, allow_nil?: true, constraints: [max_length: 100])
      argument(:asset_type, :atom, allow_nil?: true, constraints: [one_of: @asset_types])
      argument(:category_id, :uuid, allow_nil?: true)
      argument(:tag, :string, allow_nil?: true, constraints: [max_length: 30])
      filter(expr(visibility == :teams and lifecycle != :retired))
      prepare(Idavoll.Catalogue.Preparations.MarketplaceSearch)
    end

    update :redact do
      require_atomic?(false)
      accept([])

      argument :secret, :string do
        allow_nil?(false)
        sensitive?(true)
        constraints(trim?: false, allow_empty?: false)
      end

      argument :reason, :string do
        allow_nil?(true)
        sensitive?(true)
        constraints(max_length: 500, trim?: false)
      end

      validate(Idavoll.Catalogue.Validations.RedactionReason)
      change(Idavoll.Catalogue.Changes.RedactSecret)
    end

    update :retire do
      require_atomic?(false)
      accept([])
      validate(attribute_does_not_equal(:lifecycle, :retired), message: "is already retired")
      change(set_attribute(:lifecycle, :retired))
      change(set_attribute(:retired_at, &DateTime.utc_now/0))
    end
  end

  policies do
    # Ordinary reads are owner and share based; governance reads have a separate admin policy.
    # Owner, or a member of a team the asset is shared with (spec 0003, invariant I3).
    policy action([:read, :my_assets, :marketplace]) do
      authorize_if(expr(owner_id == ^actor(:id)))
      # Retired assets are only for their owner (invariant I3, spec 0005).
      authorize_if(
        expr(lifecycle != :retired and exists(shares.team.memberships, user_id == ^actor(:id)))
      )
    end

    policy action([:governance_index, :governance_show, :view_content_as_governance]) do
      authorize_if(actor_attribute_equals(:role, :governance_admin))
    end

    policy action(:register) do
      authorize_if(actor_attribute_equals(:status, :active))
    end

    # Only the owner changes an asset (spec 0002, security test S2). Governance actions come later.
    policy action(:redact) do
      authorize_if(expr(owner_id == ^actor(:id)))

      authorize_if(
        expr(
          ^actor(:role) == :governance_admin and
            exists(
              governance_accesses,
              admin_id == ^actor(:id) and expires_at > now() and not exists(revocation, true)
            )
        )
      )
    end

    policy action([:update_details, :replace_content, :retire, :share_with_teams, :make_private]) do
      authorize_if(expr(owner_id == ^actor(:id)))
    end
  end
end
