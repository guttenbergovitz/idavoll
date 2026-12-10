defmodule Idavoll.Catalogue do
  @moduledoc """
  Facade for the asset catalogue (domain model, sections 1 and 6). Web, MCP and later REST
  call these functions with a scope; Ash policies on `Idavoll.Catalogue.Asset` decide access.
  """
  import Ecto.Query, only: [from: 2]
  require Ash.Query

  alias Idavoll.Accounts.Scope
  alias Idavoll.Catalogue.{Asset, IdempotencyKey}
  alias Idavoll.Repo

  @detail_loads [
    :access_methods,
    :prerequisites,
    revisions: Ash.Query.sort(Idavoll.Catalogue.AssetRevision, number: :desc)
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

  @doc "The scope user's own assets, newest first, including retired ones (spec 0002)."
  def list_my_assets(%Scope{} = scope) do
    Asset
    |> Ash.Query.for_read(:my_assets, %{}, Scope.ash_opts(scope))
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

  @doc "Stores new pasted content as the next revision. Earlier revisions are kept unchanged."
  def replace_content(%Scope{} = scope, %Asset{} = asset, content) do
    asset
    |> Ash.Changeset.for_update(:replace_content, %{content: content}, Scope.ash_opts(scope))
    |> Ash.update()
  end

  @doc "Retires an asset: hidden from discovery, kept in My Apps and history. No hard delete."
  def retire_asset(%Scope{} = scope, %Asset{} = asset) do
    asset
    |> Ash.Changeset.for_update(:retire, %{}, Scope.ash_opts(scope))
    |> Ash.update()
  end

  def owner?(%Scope{user: %{id: id}}, %Asset{owner_id: id}), do: true
  def owner?(_scope, _asset), do: false

  def register_form(%Scope{} = scope, params \\ %{}),
    do:
      AshPhoenix.Form.for_create(
        Asset,
        :register,
        Scope.ash_opts(scope) ++ [as: "asset", params: params]
      )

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
