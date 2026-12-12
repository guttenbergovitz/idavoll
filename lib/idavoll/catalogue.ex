defmodule Idavoll.Catalogue do
  @moduledoc """
  Facade for the asset catalogue (domain model, sections 1 and 6). Web, MCP and later REST
  call these functions with a scope; Ash policies on `Idavoll.Catalogue.Asset` decide access.
  """
  import Ecto.Query, only: [from: 2]
  require Ash.Query

  alias Idavoll.Accounts.Scope

  alias Idavoll.Catalogue.{
    ArtifactFile,
    ArtifactStorage,
    Asset,
    AssetArtifact,
    AssetRedaction,
    Category,
    GovernanceAccess,
    GovernanceAccessRevocation,
    GovernanceContentRead,
    IdempotencyKey,
    PendingAction,
    Platform,
    SkillArchive
  }

  alias Idavoll.Repo

  @detail_loads [
    :platform,
    :category,
    :access_methods,
    :prerequisites,
    :shares,
    revisions:
      Idavoll.Catalogue.AssetRevision
      |> Ash.Query.sort(number: :desc)
      |> Ash.Query.load(:artifact)
  ]

  @doc """
  Registers an asset owned by the scope's user.

  With `idempotency_key:`, a retry with the same key and payload returns the original asset
  (`{:ok, asset, :replayed}`); the same key with a different payload is rejected (I11).
  """
  def register_asset(%Scope{} = scope, params, opts \\ []) do
    params = put_provenance(scope, params)

    case Keyword.get(opts, :idempotency_key) do
      nil -> do_register(scope, params)
      key -> register_idempotent(scope, params, to_string(key))
    end
  end

  # Registration method is provenance set by the server (ADR 0007): MCP cannot claim to be the web form.
  defp put_provenance(%Scope{channel: :mcp}, params),
    do: params |> Map.drop(["registered_via"]) |> Map.put(:registered_via, :mcp)

  defp put_provenance(_scope, params), do: params

  defp do_register(scope, params) do
    Asset
    |> Ash.Changeset.for_create(:register, params, Scope.ash_opts(scope))
    |> Ash.create()
  end

  defp register_idempotent(%Scope{user: %{id: user_id}} = scope, params, key) do
    hash = IdempotencyKey.request_hash(params)

    fn ->
      # A row lock cannot protect a key that does not exist yet, so serialise on (user, key)
      # with a transaction-scoped advisory lock first (spec 0001, section 2).
      Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
        "idempotency:#{user_id}:#{key}"
      ])

      existing =
        Repo.one(
          from k in IdempotencyKey,
            where: k.user_id == ^user_id and k.key == ^key,
            lock: "FOR UPDATE"
        )

      replay_or_register(scope, params, key, hash, existing)
    end
    |> Repo.transaction()
    |> case do
      {:ok, {asset, :replayed}} -> {:ok, asset, :replayed}
      {:ok, {asset, :created}} -> {:ok, asset}
      {:error, _} = error -> error
    end
  end

  defp replay_or_register(scope, _params, _key, hash, %IdempotencyKey{
         request_hash: hash,
         asset_id: asset_id
       }) do
    {:ok, asset} = get_asset(scope, asset_id)
    {asset, :replayed}
  end

  defp replay_or_register(_scope, _params, _key, _hash, %IdempotencyKey{}),
    do: Repo.rollback(:idempotency_key_reused)

  defp replay_or_register(%Scope{user: %{id: user_id}} = scope, params, key, hash, nil) do
    with {:ok, asset} <- do_register(scope, params),
         {:ok, _} <-
           Repo.insert(%IdempotencyKey{
             user_id: user_id,
             key: key,
             request_hash: hash,
             asset_id: asset.id
           }) do
      {asset, :created}
    else
      {:error, error} -> Repo.rollback(error)
    end
  end

  @doc "Selectable platforms by name; `include_retired: true` lists retired ones too (spec 0011)."
  def list_platforms(%Scope{} = scope, opts \\ []) do
    query =
      Platform
      |> Ash.Query.for_read(:read, %{}, Scope.ash_opts(scope))
      |> Ash.Query.sort(name: :asc)

    query =
      if Keyword.get(opts, :include_retired, false),
        do: query,
        else: Ash.Query.filter(query, is_nil(retired_at))

    Ash.read(query)
  end

  @doc "Adds a platform that starts under review. Governance admins only."
  def add_platform(%Scope{} = scope, params) do
    Platform
    |> Ash.Changeset.for_create(:add, Map.new(params), Scope.ash_opts(scope))
    |> Ash.create()
  end

  def set_platform_status(%Scope{} = scope, %Platform{} = platform, status) do
    platform
    |> Ash.Changeset.for_update(:set_status, %{status: status}, Scope.ash_opts(scope))
    |> Ash.update()
  end

  def set_platform_blocking(%Scope{} = scope, %Platform{} = platform, blocking)
      when is_boolean(blocking) do
    platform
    |> Ash.Changeset.for_update(
      :set_blocking,
      %{block_registration: blocking},
      Scope.ash_opts(scope)
    )
    |> Ash.update()
  end

  def retire_platform(%Scope{} = scope, %Platform{} = platform) do
    platform
    |> Ash.Changeset.for_update(:retire, %{}, Scope.ash_opts(scope))
    |> Ash.update()
  end

  @doc "Selectable categories by name; `include_retired: true` lists retired ones too (spec 0014)."
  def list_categories(%Scope{} = scope, opts \\ []) do
    query =
      Category
      |> Ash.Query.for_read(:read, %{}, Scope.ash_opts(scope))
      |> Ash.Query.sort(name: :asc)

    query =
      if Keyword.get(opts, :include_retired, false),
        do: query,
        else: Ash.Query.filter(query, is_nil(retired_at))

    Ash.read(query)
  end

  @doc "Adds a category. Governance admins only."
  def add_category(%Scope{} = scope, params) do
    Category
    |> Ash.Changeset.for_create(:add, Map.new(params), Scope.ash_opts(scope))
    |> Ash.create()
  end

  @doc "Retires a category: it can no longer be chosen; assets that have it keep it."
  def retire_category(%Scope{} = scope, %Category{} = category) do
    category
    |> Ash.Changeset.for_update(:retire, %{}, Scope.ash_opts(scope))
    |> Ash.update()
  end

  @doc "A selectable category by its stable key, for MCP."
  def get_category_by_key(%Scope{} = scope, key) when is_binary(key) do
    with {:ok, categories} <- list_categories(scope),
         %Category{} = category <- Enum.find(categories, &(&1.key == key)) do
      {:ok, category}
    else
      _ -> {:error, :unknown_category}
    end
  end

  @doc """
  Tags in use on assets the scope can see (its own and those shared with it), most used first,
  for suggestions in the forms. Tags of assets the scope cannot see never appear (spec 0014).
  """
  def known_tags(%Scope{} = scope, limit \\ 50) do
    with {:ok, own} <- list_my_assets(scope),
         {:ok, shared} <- search_marketplace(scope) do
      (own ++ shared)
      |> Enum.uniq_by(& &1.id)
      |> Enum.flat_map(& &1.tags)
      |> Enum.frequencies()
      |> Enum.sort_by(fn {tag, count} -> {-count, tag} end)
      |> Enum.take(limit)
      |> Enum.map(&elem(&1, 0))
    else
      _ -> []
    end
  end

  @doc "Opens a time-boxed content grant for a governance admin; the reason is required (ADR 0010)."
  def open_governance_access(%Scope{} = scope, asset_id, reason) do
    GovernanceAccess
    |> Ash.Changeset.for_create(
      :open,
      %{asset_id: asset_id, reason: reason, channel: to_string(scope.channel)},
      actor: scope.user
    )
    |> Ash.create()
  end

  @doc "All assets, metadata only, for governance admins (spec 0006, section 1). Filters: `:visibility`, `:lifecycle`, `:platform_id`, `:category_id` and `:flagged` (on a currently prohibited platform, derived)."
  def list_governance_assets(%Scope{} = scope, filters \\ %{}) do
    scope |> governance_query(filters) |> Ash.read()
  end

  @governance_page_size 50

  @doc """
  One page of `list_governance_assets/2`, newest first (bead idavoll-2be.26): `%{assets:,
  page:, pages:, total:}`. Pages start at 1; a page past the end is the last page.

  ponytail: offset pagination. Ceiling: deep pages get slower and an asset added while paging
  shifts the rest by one. Upgrade path: keyset pagination on `inserted_at` and `id`.
  """
  def page_governance_assets(%Scope{} = scope, filters \\ %{}, page \\ 1) do
    query = governance_query(scope, filters)

    with {:ok, total} <- Ash.count(query) do
      pages = max(div(total + @governance_page_size - 1, @governance_page_size), 1)
      page = page |> max(1) |> min(pages)

      with {:ok, assets} <-
             query
             |> Ash.Query.offset((page - 1) * @governance_page_size)
             |> Ash.Query.limit(@governance_page_size)
             |> Ash.read() do
        {:ok, %{assets: assets, page: page, pages: pages, total: total}}
      end
    end
  end

  defp governance_query(scope, filters) do
    Asset
    |> Ash.Query.for_read(:governance_index, %{}, Scope.ash_opts(scope))
    |> filter_visibility(filters[:visibility])
    |> filter_lifecycle(filters[:lifecycle])
    |> filter_platform(filters[:platform_id])
    |> filter_category(filters[:category_id])
    |> filter_flagged(filters[:flagged])
    |> Ash.Query.load([:platform, :category])
  end

  defp filter_platform(query, nil), do: query
  defp filter_platform(query, id), do: Ash.Query.filter(query, platform_id == ^id)

  defp filter_category(query, nil), do: query
  defp filter_category(query, id), do: Ash.Query.filter(query, category_id == ^id)

  defp filter_flagged(query, true), do: Ash.Query.filter(query, platform.status == :prohibited)
  defp filter_flagged(query, _), do: query

  defp filter_visibility(query, nil), do: query

  defp filter_visibility(query, visibility),
    do: Ash.Query.filter(query, visibility == ^visibility)

  defp filter_lifecycle(query, nil), do: query
  defp filter_lifecycle(query, lifecycle), do: Ash.Query.filter(query, lifecycle == ^lifecycle)

  @doc "One asset's metadata for governance admins; never loads content."
  def get_governance_asset(%Scope{} = scope, id) do
    with {:ok, _} <- Ecto.UUID.cast(id),
         {:ok, %Asset{} = asset} <-
           Asset
           |> Ash.Query.for_read(:governance_show, %{id: id}, Scope.ash_opts(scope))
           |> Ash.Query.load(:platform)
           |> Ash.read_one() do
      {:ok, asset}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc "Full asset content for an admin with an active grant; anything else is not found (S22)."
  def governance_content(%Scope{} = scope, id) do
    with {:ok, _} <- Ecto.UUID.cast(id),
         {:ok, %Asset{} = asset} <-
           Asset
           |> Ash.Query.for_read(:view_content_as_governance, %{id: id}, Scope.ash_opts(scope))
           |> Ash.Query.load(@detail_loads)
           |> Ash.read_one() do
      {:ok, asset}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc "Paper trail of an asset for governance admins: metadata only (spec 0006, section 2)."
  def asset_history(%Scope{user: user}, asset_id) do
    if Idavoll.Accounts.User.governance_admin?(user) do
      history =
        Repo.all(
          from v in "assets_versions",
            where: v.version_source_id == type(^asset_id, :binary_id),
            order_by: [desc: v.version_inserted_at],
            select: %{
              action: v.version_action_name,
              actor_id: type(v.actor_id, :binary_id),
              channel: v.channel,
              changes: v.changes,
              details: v.details,
              at: v.version_inserted_at
            }
        )
        |> Enum.map(fn entry ->
          entry
          |> Map.drop([:changes, :details])
          |> Map.put(:changed_fields, changed_field_names(entry.changes))
          |> Map.put(:notes, confirmation_notes(entry.details))
        end)

      {:ok, history}
    else
      {:error, :forbidden}
    end
  end

  # Only the warning confirmations are shown; they hold platform keys and pattern names, never text.
  defp confirmation_notes(details) when is_map(details) do
    platform =
      case details["platform_warning_confirmed"] do
        key when is_binary(key) -> ["Prohibited platform confirmed: #{key}"]
        _ -> []
      end

    secrets =
      case details["secret_warning_confirmed"] do
        hits when is_list(hits) ->
          for %{"field" => field, "pattern" => pattern} <- hits,
              do: "Secret warning confirmed: #{field} (#{pattern})"

        _ ->
          []
      end

    platform ++ secrets
  end

  defp confirmation_notes(_), do: []

  @doc "Recent platform changes for governance admins: who, what and when, from the paper trail."
  def platform_history(%Scope{user: user}, limit \\ 20) do
    if Idavoll.Accounts.User.governance_admin?(user) do
      history =
        Repo.all(
          from v in "platforms_versions",
            left_join: p in "platforms",
            on: p.id == v.version_source_id,
            order_by: [desc: v.version_inserted_at],
            limit: ^limit,
            select: %{
              action: v.version_action_name,
              actor_id: type(v.actor_id, :binary_id),
              channel: v.channel,
              platform_name: p.name,
              changes: v.changes,
              at: v.version_inserted_at
            }
        )
        |> Enum.map(fn entry ->
          entry |> Map.delete(:changes) |> Map.put(:summary, platform_summary(entry.changes))
        end)

      {:ok, history}
    else
      {:error, :forbidden}
    end
  end

  defp platform_summary(changes) when is_map(changes) do
    Enum.flat_map(changes, fn
      {"status", status} -> ["status: #{status}"]
      {"block_registration", true} -> ["blocking registration"]
      {"block_registration", false} -> ["not blocking"]
      {"retired_at", at} when not is_nil(at) -> ["retired"]
      _ -> []
    end)
    |> Enum.sort()
  end

  defp platform_summary(_), do: []

  defp changed_field_names(changes) when is_map(changes),
    do: changes |> Map.keys() |> Enum.map(&to_string/1) |> Enum.sort()

  defp changed_field_names(_), do: []

  @doc "Redacts one exact secret from an asset and records an append-only audit row (spec 0007)."
  def redact(scope, asset_id, secret, reason \\ nil)

  def redact(%Scope{} = scope, asset_id, secret, reason) when is_binary(secret) do
    Repo.transaction(fn ->
      with {:ok, asset} <- redaction_asset(scope, asset_id),
           {:ok, redacted} <-
             asset
             |> Ash.Changeset.for_update(
               :redact,
               %{secret: secret, reason: reason},
               Scope.ash_opts(scope)
             )
             |> Ash.update() do
        %{replacements: Ash.Resource.get_metadata(redacted, :redaction_replacements)}
      else
        {:error, error} -> Repo.rollback(error)
      end
    end)
    |> case do
      {:ok, result} -> {:ok, result}
      {:error, :no_match} -> {:error, :no_match}
      {:error, :not_found} -> {:error, :not_found}
      {:error, error} -> {:error, error}
    end
  end

  def redact(%Scope{}, _asset_id, _secret, _reason), do: {:error, :invalid_secret}

  defp redaction_asset(%Scope{user: %{role: :governance_admin, id: user_id}} = scope, asset_id) do
    case get_governance_asset(scope, asset_id) do
      {:ok, metadata} when metadata.owner_id == user_id -> get_asset(scope, asset_id)
      {:ok, _metadata} -> governance_content(scope, asset_id)
      _ -> {:error, :not_found}
    end
  end

  defp redaction_asset(%Scope{} = scope, asset_id), do: get_asset(scope, asset_id)

  @doc "Lists append-only redaction records visible to the asset owner or governance admins."
  def list_redactions(%Scope{} = scope, %Asset{id: asset_id}),
    do: list_redactions(scope, asset_id)

  def list_redactions(%Scope{} = scope, asset_id) when is_binary(asset_id) do
    AssetRedaction
    |> Ash.Query.for_read(:for_asset, %{asset_id: asset_id}, Scope.ash_opts(scope))
    |> Ash.read()
  end

  @doc "Who opened which grant and why, with its revocation and reads, for governance admins only."
  def list_governance_accesses(%Scope{} = scope, asset_id) do
    GovernanceAccess
    |> Ash.Query.for_read(:for_asset, %{asset_id: asset_id}, Scope.ash_opts(scope))
    |> Ash.Query.load([:revocation, :reads])
    |> Ash.read()
  end

  @doc """
  Ends a grant before it expires (bead idavoll-2be.26). Recorded as its own row, since grants are
  append-only. Any governance administrator may end any grant; ending one twice is refused.
  """
  def revoke_governance_access(%Scope{} = scope, access_id) do
    GovernanceAccessRevocation
    |> Ash.Changeset.for_create(
      :revoke,
      %{access_id: access_id, channel: to_string(scope.channel)},
      Scope.ash_opts(scope)
    )
    |> Ash.create()
  end

  @doc """
  The scope user's own grant for an asset that is open now: not expired and not ended. `nil`
  when there is none.
  """
  def active_governance_access(%Scope{user: %{id: admin_id}} = scope, asset_id) do
    case list_governance_accesses(scope, asset_id) do
      {:ok, accesses} ->
        now = DateTime.utc_now()

        Enum.find(accesses, fn access ->
          access.admin_id == admin_id and is_nil(access.revocation) and
            DateTime.compare(access.expires_at, now) == :gt
        end)

      _ ->
        nil
    end
  end

  def active_governance_access(_scope, _asset_id), do: nil

  @doc """
  Records that the administrator actually read content under their open grant (bead
  idavoll-2be.26): `:view` on the governance page or `:download` of a file. Without an open grant
  nothing is recorded, since nothing could be read.
  """
  def record_governance_read(%Scope{} = scope, asset_id, kind) when kind in [:view, :download] do
    case active_governance_access(scope, asset_id) do
      nil ->
        {:error, :no_active_access}

      access ->
        GovernanceContentRead
        |> Ash.Changeset.for_create(
          :record,
          %{access_id: access.id, kind: kind},
          Scope.ash_opts(scope)
        )
        |> Ash.create()
    end
  end

  @doc "The scope user's own assets, newest first, including retired ones (spec 0002)."
  def list_my_assets(%Scope{} = scope) do
    Asset
    |> Ash.Query.for_read(:my_assets, %{}, Scope.ash_opts(scope))
    |> Ash.Query.load(:category)
    |> Ash.read()
  end

  @doc "Edits descriptive fields, access methods and prerequisites. Owner only."
  def update_asset(%Scope{} = scope, %Asset{} = asset, params) do
    asset
    |> Ash.Changeset.for_update(:update_details, params, Scope.ash_opts(scope))
    |> Ash.update()
  end

  def update_form(%Scope{} = scope, %Asset{} = asset),
    do: AshPhoenix.Form.for_update(asset, :update_details, Scope.ash_opts(scope) ++ [as: "asset"])

  @doc """
  Stores new pasted content, or the `file:` option (`%{filename:, data:}`), as the next
  revision. Earlier revisions are kept unchanged.
  """
  def replace_content(%Scope{} = scope, %Asset{} = asset, content, opts \\ []) do
    input = %{
      content: content,
      file: Keyword.get(opts, :file),
      confirm_secret_risk: Keyword.get(opts, :confirm_secret_risk, false)
    }

    asset
    |> Ash.Changeset.for_update(:replace_content, input, Scope.ash_opts(scope))
    |> Ash.update()
  end

  @doc """
  Updates details and, when `content` is given, saves it as the next revision, all or nothing
  (spec 0005, section 2). Returns the reloaded asset.
  """
  def update_asset_and_content(%Scope{} = scope, %Asset{} = asset, details, content, opts \\ []) do
    details = Map.new(details)
    details = Map.drop(details, [:confirm_secret_risk, :confirm_platform_risk])

    Repo.transaction(fn ->
      with {:ok, asset} <- maybe_update(scope, asset, details, opts),
           {:ok, asset} <- maybe_replace(scope, asset, content, opts),
           {:ok, asset} <- get_asset(scope, asset.id) do
        asset
      else
        {:error, error} -> Repo.rollback(error)
      end
    end)
  end

  defp maybe_update(_scope, asset, details, _opts) when details == %{}, do: {:ok, asset}

  defp maybe_update(scope, asset, details, opts),
    do: update_asset(scope, asset, put_confirmation(details, opts))

  defp maybe_replace(_scope, asset, nil, _opts), do: {:ok, asset}

  defp maybe_replace(scope, asset, content, opts),
    do: replace_content(scope, asset, content, opts)

  defp put_confirmation(details, opts) do
    details
    |> Map.put(:confirm_secret_risk, Keyword.get(opts, :confirm_secret_risk, false))
    |> Map.put(:confirm_platform_risk, Keyword.get(opts, :confirm_platform_risk, false))
  end

  @doc "Retires an asset: hidden from discovery, kept in My Apps and history. No hard delete."
  def retire_asset(%Scope{} = scope, %Asset{} = asset) do
    asset
    |> Ash.Changeset.for_update(:retire, %{}, Scope.ash_opts(scope))
    |> Ash.update()
  end

  @doc "Shares the asset with the given teams (replacing earlier shares). Owner only, own teams only."
  def share(%Scope{} = scope, %Asset{} = asset, team_ids) do
    asset
    |> Ash.Changeset.for_update(:share_with_teams, %{team_ids: team_ids}, Scope.ash_opts(scope))
    |> Ash.update()
  end

  def make_private(%Scope{} = scope, %Asset{} = asset) do
    asset
    |> Ash.Changeset.for_update(:make_private, %{}, Scope.ash_opts(scope))
    |> Ash.update()
  end

  @doc """
  Records a share or retire an assistant asked for, without changing the asset (spec 0005,
  section 3). The owner confirms it in a browser. `team_ids` only matters for sharing.
  """
  def request_action(%Scope{} = scope, %Asset{} = asset, action, params, opts \\ [])
      when action in [:share_with_teams, :retire] do
    # Read the asset again, so the digest is of what is stored now and not of a copy in memory.
    with {:ok, current} <- get_asset(scope, asset.id) do
      PendingAction
      |> Ash.Changeset.for_create(
        :request,
        %{
          asset_id: asset.id,
          action: action,
          params: params,
          requested_via: to_string(scope.channel),
          token_id: opts[:token_id],
          revision_number: current_revision_number(current),
          asset_digest: asset_digest(current)
        },
        Scope.ash_opts(scope)
      )
      |> Ash.create()
    end
  end

  @doc """
  A fingerprint of what a person sees when they decide to share an asset: its descriptive
  fields, the connector details and the current revision. Sharing, platform and lifecycle are
  left out because the request itself changes them.
  """
  def asset_digest(%Asset{} = asset) do
    revision = List.first(asset.revisions || [])

    [
      asset.title,
      asset.summary,
      asset.asset_type,
      asset.source_kind,
      asset.external_url,
      asset.usage_notes,
      asset.execution_notes,
      asset.endpoint_url,
      asset.auth_method,
      asset.data_touched,
      asset.content_language,
      revision && {revision.number, revision.content_sha256}
    ]
    |> :erlang.term_to_binary()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  defp current_revision_number(%Asset{revisions: [%{number: number} | _]}), do: number
  defp current_revision_number(_asset), do: nil

  @doc """
  True when a request to share was made for different content than the asset has now, or cannot
  be checked (made before digests were recorded). Declining is always possible.
  """
  def stale_request?(
        %PendingAction{action: :share_with_teams, asset_digest: digest},
        %Asset{} = asset
      ),
      do: digest != asset_digest(asset)

  def stale_request?(%PendingAction{}, %Asset{}), do: false

  @doc "Open (undecided, unexpired) requests for an asset. Owner only."
  def list_pending(%Scope{} = scope, %Asset{} = asset) do
    PendingAction
    |> Ash.Query.for_read(:open_for_asset, %{asset_id: asset.id}, Scope.ash_opts(scope))
    |> Ash.read()
  end

  @doc """
  Confirms an open request and runs it as the owner on the web channel, with the request id in
  the history details. Only from a browser session; each request is used once.
  """
  def confirm_pending(%Scope{channel: :web} = scope, id),
    do: decide_pending(scope, id, :confirmed)

  def confirm_pending(%Scope{}, _id), do: {:error, :not_found}

  @doc "Declines an open request. Nothing changes on the asset."
  def decline_pending(%Scope{channel: :web} = scope, id), do: decide_pending(scope, id, :declined)
  def decline_pending(%Scope{}, _id), do: {:error, :not_found}

  defp decide_pending(scope, id, status) do
    Repo.transaction(fn ->
      # The row lock makes a second, concurrent confirmation wait and then find nothing open.
      with {:ok, pending} <- open_pending(scope, id),
           :ok <- check_unchanged(scope, pending, status),
           {:ok, pending} <-
             pending
             |> Ash.Changeset.for_update(:decide, %{status: status}, Scope.ash_opts(scope))
             |> Ash.update(),
           {:ok, _} <- maybe_run(scope, pending) do
        pending
      else
        {:error, error} -> Repo.rollback(error)
      end
    end)
  end

  # Confirming a share means "share what I saw". If the asset was edited since, nothing is shared
  # and the request stays open so it can be declined (bead idavoll-2be.22).
  defp check_unchanged(_scope, _pending, :declined), do: :ok

  defp check_unchanged(scope, pending, :confirmed) do
    with {:ok, asset} <- get_asset(scope, pending.asset_id) do
      if stale_request?(pending, asset), do: {:error, :content_changed}, else: :ok
    end
  end

  defp open_pending(scope, id) do
    with {:ok, _} <- Ecto.UUID.cast(id),
         {:ok, %PendingAction{} = pending} <-
           PendingAction
           |> Ash.Query.filter(id == ^id and status == :pending and expires_at > now())
           |> Ash.Query.lock("FOR UPDATE")
           |> Ash.read_one(Scope.ash_opts(scope)) do
      {:ok, pending}
    else
      _ -> {:error, :not_found}
    end
  end

  defp maybe_run(_scope, %PendingAction{status: :declined} = pending), do: {:ok, pending}

  defp maybe_run(scope, %PendingAction{} = pending) do
    opts = Scope.ash_opts(scope, %{"pending_action_id" => pending.id})

    with {:ok, asset} <- get_asset(scope, pending.asset_id) do
      {action, args} =
        case {pending.action, Map.get(pending.params, "team_ids", [])} do
          {:retire, _} -> {:retire, %{}}
          {:share_with_teams, []} -> {:make_private, %{}}
          {:share_with_teams, team_ids} -> {:share_with_teams, %{team_ids: team_ids}}
        end

      asset |> Ash.Changeset.for_update(action, args, opts) |> Ash.update()
    end
  end

  @doc "Team ids the asset is shared with."
  def shared_team_ids(%Asset{shares: shares}) when is_list(shares),
    do: Enum.map(shares, & &1.team_id)

  def shared_team_ids(_asset), do: []

  @doc """
  The marketplace: shared, non-retired assets the scope can see, newest first (spec 0003).
  `filters` accepts `:query` (words in title or summary), `:asset_type`, `:category_id` and `:tag`.
  """
  def search_marketplace(%Scope{} = scope, filters \\ %{}) do
    args = %{
      query: blank_to_nil(filters[:query]),
      asset_type: filters[:asset_type],
      category_id: filters[:category_id],
      tag: blank_to_nil(filters[:tag])
    }

    Asset
    |> Ash.Query.for_read(:marketplace, args, Scope.ash_opts(scope))
    |> Ash.Query.load([:access_methods, :category])
    |> Ash.read()
  end

  defp blank_to_nil(value) when is_binary(value),
    do: if(String.trim(value) == "", do: nil, else: String.trim(value))

  defp blank_to_nil(value), do: value

  def owner?(%Scope{user: %{id: id}}, %Asset{owner_id: id}), do: true
  def owner?(_scope, _asset), do: false

  def register_form(%Scope{} = scope, params \\ %{}),
    do:
      AshPhoenix.Form.for_create(
        Asset,
        :register,
        Scope.ash_opts(scope) ++ [as: "asset", params: params]
      )

  @doc "A selectable platform by its stable key, for MCP and imports."
  def get_platform_by_key(%Scope{} = scope, key) when is_binary(key) do
    with {:ok, platforms} <- list_platforms(scope),
         %Platform{} = platform <- Enum.find(platforms, &(&1.key == key)) do
      {:ok, platform}
    else
      _ -> {:error, :unknown_platform}
    end
  end

  @doc "An asset the scope may read, with access methods, prerequisites and revisions. Not visible is not found (T1)."
  def get_asset(%Scope{} = scope, id) do
    with {:ok, _} <- Ecto.UUID.cast(id),
         {:ok, %Asset{} = asset} <-
           Asset
           |> Ash.Query.filter(id == ^id)
           |> Ash.Query.load(@detail_loads)
           |> Ash.read_one(Scope.ash_opts(scope)) do
      {:ok, asset}
    else
      {:ok, nil} -> {:error, :not_found}
      :error -> {:error, :not_found}
      {:error, _} -> {:error, :not_found}
    end
  end

  @doc """
  A revision of an asset the scope may read: the owner any revision, everyone else only the
  current one, as on the asset page (spec 0005, section 4). `nil` means the current revision.
  """
  def get_revision(%Scope{} = scope, asset_id, number \\ nil) do
    with {:ok, asset} <- get_asset(scope, asset_id),
         [current | _] = revisions <- asset.revisions,
         {:ok, revision} <- fetch_revision(revisions, current, number, owner?(scope, asset)) do
      {:ok, asset, revision}
    else
      {:error, _} = error -> error
      _ -> {:error, :not_found}
    end
  end

  # A reader who pinned a revision that has since been replaced is told so, because they got
  # that number from an earlier response, and the answer shows nothing they could not see.
  defp fetch_revision(revisions, current, number, owner?) do
    case pick_revision(revisions, current, number, owner?) do
      %{} = revision ->
        {:ok, revision}

      nil when is_integer(number) and number >= 1 and number < current.number ->
        {:error, :revision_changed}

      nil ->
        {:error, :not_found}
    end
  end

  @doc """
  A slice of the text of a revision already authorised through `get_revision/3`: inline content,
  or a text file read in bounded chunks from storage. PDF and zip files have no text
  (`{:error, :binary_artifact}`). Offsets count Unicode code points, as PostgreSQL does for files.
  """
  def revision_chunk(
        %{artifact: %AssetArtifact{media_type: media_type}} = revision,
        offset,
        length
      ) do
    if ArtifactFile.text?(media_type),
      do: ArtifactStorage.fetch_text(revision.id, offset, length),
      else: {:error, :binary_artifact}
  end

  def revision_chunk(revision, offset, length),
    do: {:ok, text_chunk(revision.content || "", offset, length)}

  @doc """
  Like `revision_chunk/3`, but a skill stored as a zip reads the text of its `SKILL.md`
  (spec 0011, section 4). The chunk then carries the SHA-256 of that text.
  """
  def revision_chunk(%Asset{} = asset, revision, offset, length) do
    case skill_info(asset, revision) do
      {:ok, info} ->
        sha256 = Base.encode16(:crypto.hash(:sha256, info.skill_md), case: :lower)
        {:ok, info.skill_md |> text_chunk(offset, length) |> Map.put(:sha256, sha256)}

      :error ->
        revision_chunk(revision, offset, length)
    end
  end

  defp text_chunk(content, offset, length) do
    codepoints = String.codepoints(content)

    %{
      text: codepoints |> Enum.slice(offset, length) |> Enum.join(),
      total_length: length(codepoints),
      suspicious?: ArtifactFile.suspicious?(content)
    }
  end

  @doc """
  Name, description, `SKILL.md` text and file list of a skill stored as a zip. The revision must
  already be authorised by the caller. The archive is read in memory, never unpacked.
  """
  def skill_info(%Asset{asset_type: :skill}, %{
        id: revision_id,
        artifact: %AssetArtifact{media_type: "application/zip"}
      }) do
    with {:ok, data} <- ArtifactStorage.fetch(revision_id),
         {:ok, info} <- SkillArchive.parse(data) do
      {:ok, info}
    else
      _ -> :error
    end
  end

  def skill_info(_asset, _revision), do: :error

  defp pick_revision(_revisions, current, nil, _owner?), do: current

  defp pick_revision(revisions, _current, number, true),
    do: Enum.find(revisions, &(&1.number == number))

  defp pick_revision(_revisions, %{number: number} = current, number, false), do: current
  defp pick_revision(_revisions, _current, _number, false), do: nil

  @doc """
  The stored file of a revision for a download (spec 0010, section 4), with the same access
  rules as reading content: the owner any revision, readers of a shared asset the current one,
  a governance admin the current one while their own grant is active. Anything else is not found.
  """
  def fetch_artifact(%Scope{} = scope, asset_id, revision_id) do
    with {:ok, _} <- Ecto.UUID.cast(revision_id),
         {:ok, asset, access} <- readable_asset(scope, asset_id),
         %{artifact: %{} = artifact} = revision <-
           pick_revision_by_id(asset.revisions, revision_id, access == :owner),
         {:ok, data} <- ArtifactStorage.fetch(revision.id) do
      {:ok,
       %{
         asset: asset,
         revision: revision,
         artifact: artifact,
         data: data,
         access: access
       }}
    else
      _ -> {:error, :not_found}
    end
  end

  defp readable_asset(scope, asset_id) do
    case get_asset(scope, asset_id) do
      {:ok, asset} -> {:ok, asset, if(owner?(scope, asset), do: :owner, else: :member)}
      {:error, _} -> granted_asset(scope, asset_id)
    end
  end

  defp granted_asset(scope, asset_id) do
    case governance_content(scope, asset_id) do
      {:ok, asset} -> {:ok, asset, :governance}
      {:error, _} -> :error
    end
  end

  defp pick_revision_by_id([current | _], id, false), do: if(current.id == id, do: current)
  defp pick_revision_by_id(revisions, id, true), do: Enum.find(revisions, &(&1.id == id))
  defp pick_revision_by_id([], _id, _owner?), do: nil

  @doc """
  Visible assets whose title shares a word with `title`, for "does it exist already?" hints.
  Uses the same read policy as every other read, so it cannot leak invisible titles (S3).
  """
  def similar_assets(%Scope{user: nil}, _title), do: []

  def similar_assets(%Scope{} = scope, title) when is_binary(title) do
    words =
      title
      |> String.downcase()
      |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true)
      |> Enum.filter(&(String.length(&1) >= 4))
      |> Enum.take(5)

    if words == [] do
      []
    else
      # ponytail: word-level ILIKE. Ceiling: misses typos and synonyms. Upgrade path: pg_trgm (domain model, section 7).
      patterns = Enum.map(words, &"%#{escape_like(&1)}%")

      Asset
      |> Ash.Query.filter(fragment("? ILIKE ANY(?)", title, ^patterns))
      |> Ash.Query.filter(lifecycle != :retired)
      |> Ash.Query.limit(5)
      |> Ash.read!(Scope.ash_opts(scope))
    end
  end

  def similar_assets(_scope, _title), do: []

  defp escape_like(word), do: String.replace(word, ~r/[\\%_]/, "\\\\\\0")
end
