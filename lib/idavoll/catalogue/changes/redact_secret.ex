defmodule Idavoll.Catalogue.Changes.RedactSecret do
  @moduledoc """
  Replaces one exact secret throughout an asset and records counts without persisting the secret.
  """
  use Ash.Resource.Change

  alias Idavoll.Catalogue.{ArtifactFile, AssetRedaction}
  alias Idavoll.Repo

  @redaction_savepoint "idavoll_redaction_rewrites"

  @impl true
  def change(changeset, _opts, context) do
    secret = Ash.Changeset.get_argument(changeset, :secret)

    if is_binary(secret) and String.length(secret) >= 6 and changeset.valid? do
      schedule(changeset, secret, context)
    else
      changeset
    end
  end

  defp schedule(changeset, secret, context) do
    asset_id = Ash.Changeset.get_attribute(changeset, :id)
    hash = :crypto.hash(:sha256, secret) |> Base.encode16(case: :lower)
    marker = "[redacted:#{binary_part(hash, 0, 8)}]"
    reason = Ash.Changeset.get_argument(changeset, :reason)

    changeset
    |> Ash.Changeset.force_change_attribute(:updated_at, DateTime.utc_now())
    |> Ash.Changeset.before_action(fn changeset ->
      prepare_in_action(changeset, context.actor, asset_id, secret, marker, hash, reason)
    end)
  end

  defp prepare_in_action(changeset, actor, asset_id, secret, marker, hash, reason) do
    case lock_and_count(asset_id, secret, marker) do
      {:ok, replacements, _history_updates} when map_size(replacements) == 0 ->
        changeset
        |> Ash.Changeset.after_action(fn _changeset, _asset -> {:error, :no_match} end)

      {:ok, replacements, history_updates} ->
        prepare_redaction(
          changeset,
          actor,
          secret,
          marker,
          hash,
          reason,
          replacements,
          history_updates
        )

      {:error, :too_large} ->
        Ash.Changeset.add_error(changeset,
          field: :secret,
          message:
            "redaction would make a file larger than 16 MB, or the files of this asset larger than 64 MB, so nothing was changed"
        )

      {:error, _} ->
        Ash.Changeset.add_error(changeset,
          field: :secret,
          message: "redaction could not be completed"
        )
    end
  end

  defp lock_and_count(asset_id, secret, marker) do
    with :ok <- lock_asset(asset_id),
         {:ok, counts, history_updates} <- replacement_counts(asset_id, secret, marker) do
      replacements = Map.filter(counts, fn {_location, count} -> count > 0 end)
      {:ok, replacements, history_updates}
    end
  end

  defp prepare_redaction(
         changeset,
         actor,
         secret,
         marker,
         hash,
         reason,
         replacements,
         history_updates
       ) do
    metadata = Map.get(changeset.context, :paper_trail_metadata, %{})

    details =
      metadata
      |> Map.get(:details)
      |> then(fn value -> if is_map(value), do: value, else: %{} end)
      |> Map.put("replacements", replacements)

    changeset
    |> Ash.Changeset.set_context(%{
      paper_trail_metadata: Map.put(metadata, :details, details),
      redaction_replacements: replacements,
      redaction_history_updates: history_updates
    })
    |> Ash.Changeset.after_action(fn changeset, asset ->
      redact_asset(changeset, asset, actor, secret, marker, hash, reason, replacements)
    end)
  end

  defp redact_asset(changeset, asset, actor, secret, marker, hash, reason, replacements) do
    paper_trail_metadata = Map.get(changeset.context, :paper_trail_metadata, %{})
    channel = Map.get(paper_trail_metadata, :channel, "web")
    history_updates = Map.get(changeset.context, :redaction_history_updates, [])

    with :ok <-
           with_redaction_flag(fn ->
             rewrite_all(asset.id, secret, marker, replacements, history_updates)
           end),
         {:ok, _record} <- record_redaction(asset, actor, channel, reason, hash, replacements) do
      {:ok, Ash.Resource.put_metadata(asset, :redaction_replacements, replacements)}
    else
      {:error, _} -> {:error, :redaction_failed}
    end
  end

  defp replacement_counts(asset_id, secret, marker) do
    asset_id = Ecto.UUID.dump!(asset_id)

    with {:ok, revisions} <-
           count(
             """
             SELECT COALESCE(SUM((char_length(content) - char_length(replace(content, $1, ''))) / char_length($1)), 0)
             FROM asset_revisions WHERE asset_id = $2
             """,
             [secret, asset_id]
           ),
         {:ok, files} <- count_files(asset_id, secret),
         :ok <- check_growth(asset_id, secret, marker),
         {:ok, filenames} <- count_filenames(asset_id, secret),
         {:ok, usage_notes} <- count_asset_column(:usage_notes, asset_id, secret),
         {:ok, execution_notes} <- count_asset_column(:execution_notes, asset_id, secret),
         {:ok, external_url} <- count_asset_column(:external_url, asset_id, secret),
         {:ok, access_methods} <-
           count(
             """
             SELECT COALESCE(SUM(
               (char_length(COALESCE(label, '')) - char_length(replace(COALESCE(label, ''), $1, ''))) / char_length($1) +
               (char_length(COALESCE(url, '')) - char_length(replace(COALESCE(url, ''), $1, ''))) / char_length($1) +
               (char_length(COALESCE(instructions, '')) - char_length(replace(COALESCE(instructions, ''), $1, ''))) / char_length($1)
             ), 0)
             FROM access_methods WHERE asset_id = $2
             """,
             [secret, asset_id]
           ),
         {:ok, prerequisites} <-
           count(
             """
             SELECT COALESCE(SUM((char_length(description) - char_length(replace(description, $1, ''))) / char_length($1)), 0)
             FROM prerequisites WHERE asset_id = $2
             """,
             [secret, asset_id]
           ),
         {:ok, history, history_updates} <- history_replacements(asset_id, secret, marker) do
      {:ok,
       %{
         "revisions" => revisions,
         "files" => files,
         "filenames" => filenames,
         "usage_notes" => usage_notes,
         "execution_notes" => execution_notes,
         "external_url" => external_url,
         "access_methods" => access_methods,
         "prerequisites" => prerequisites,
         "history" => history
       }, history_updates}
    end
  end

  # Only text files are searched; PDF and zip bytes are never rewritten (spec 0010, section 7).
  defp count_files(asset_id, secret) do
    count(
      """
      SELECT COALESCE(SUM((char_length(t) - char_length(replace(t, $1, ''))) / char_length($1)), 0)
      FROM (
        SELECT CASE WHEN media_type = ANY($3) THEN convert_from(data, 'UTF8') ELSE '' END AS t
        FROM asset_artifacts WHERE asset_id = $2
      ) files
      """,
      [secret, asset_id, ArtifactFile.text_media_types()]
    )
  end

  # Redaction may lengthen files: each result up to 16 MB, all of an asset's files up to 64 MB.
  defp check_growth(asset_id, secret, marker) do
    result =
      Repo.query(
        """
        SELECT COALESCE(MAX(new_size), 0)::bigint, COALESCE(SUM(new_size), 0)::bigint
        FROM (
          SELECT CASE WHEN media_type = ANY($4)
                   THEN octet_length(replace(convert_from(data, 'UTF8'), $1, $2))
                   ELSE size_bytes END AS new_size
          FROM asset_artifacts WHERE asset_id = $3
        ) files
        """,
        [secret, marker, asset_id, ArtifactFile.text_media_types()],
        log: false
      )

    case result do
      {:ok, %{rows: [[largest, total]]}} ->
        if largest > ArtifactFile.max_redacted_bytes() or
             total > ArtifactFile.max_redacted_asset_bytes(),
           do: {:error, :too_large},
           else: :ok

      _ ->
        {:error, :redaction_failed}
    end
  end

  defp count_filenames(asset_id, secret) do
    count(
      """
      SELECT COALESCE(SUM((char_length(filename) - char_length(replace(filename, $1, ''))) / char_length($1)), 0)
      FROM asset_artifacts WHERE asset_id = $2
      """,
      [secret, asset_id]
    )
  end

  defp lock_asset(asset_id) do
    case Repo.query(
           "SELECT id FROM assets WHERE id = $1 FOR UPDATE",
           [Ecto.UUID.dump!(asset_id)],
           log: false
         ) do
      {:ok, %{rows: [_]}} -> :ok
      _ -> {:error, :redaction_failed}
    end
  end

  defp count_asset_column(:usage_notes, asset_id, secret) do
    count(
      """
      SELECT (char_length(COALESCE(usage_notes, '')) - char_length(replace(COALESCE(usage_notes, ''), $1, ''))) / char_length($1)
      FROM assets WHERE id = $2
      """,
      [secret, asset_id]
    )
  end

  defp count_asset_column(:execution_notes, asset_id, secret) do
    count(
      """
      SELECT (char_length(COALESCE(execution_notes, '')) - char_length(replace(COALESCE(execution_notes, ''), $1, ''))) / char_length($1)
      FROM assets WHERE id = $2
      """,
      [secret, asset_id]
    )
  end

  defp count_asset_column(:external_url, asset_id, secret) do
    count(
      """
      SELECT (char_length(COALESCE(external_url, '')) - char_length(replace(COALESCE(external_url, ''), $1, ''))) / char_length($1)
      FROM assets WHERE id = $2
      """,
      [secret, asset_id]
    )
  end

  defp count(query, params) do
    case Repo.query(query, params, log: false) do
      {:ok, %{rows: [[count]]}} when is_integer(count) -> {:ok, count}
      _ -> {:error, :redaction_failed}
    end
  end

  defp history_replacements(asset_id, secret, marker) do
    case Repo.query(
           """
           SELECT id, changes, details FROM assets_versions
           WHERE version_source_id = $1 AND (changes IS NOT NULL OR details IS NOT NULL)
           FOR UPDATE
           """,
           [asset_id],
           log: false
         ) do
      {:ok, %{rows: rows}} -> redact_history_rows(rows, secret, marker)
      _ -> {:error, :redaction_failed}
    end
  end

  defp redact_history_rows(rows, secret, marker) do
    Enum.reduce_while(rows, {:ok, 0, []}, fn row, {:ok, total, updates} ->
      case redact_history_row(row, secret, marker) do
        {:ok, 0, _update} -> {:cont, {:ok, total, updates}}
        {:ok, count, update} -> {:cont, {:ok, total + count, [update | updates]}}
        {:error, _} -> {:halt, {:error, :redaction_failed}}
      end
    end)
    |> case do
      {:ok, count, updates} -> {:ok, count, Enum.reverse(updates)}
      error -> error
    end
  end

  defp redact_history_row([id, changes, details], secret, marker) do
    with {:ok, changes, changes_count} <- redact_column(changes, secret, marker),
         {:ok, details, details_count} <- redact_column(details, secret, marker) do
      if changes_count + details_count == 0,
        do: {:ok, 0, nil},
        else: {:ok, changes_count + details_count, {id, changes, details}}
    else
      _ -> {:error, :redaction_failed}
    end
  end

  # A column that did not change stays nil in the update and is left as it is.
  defp redact_column(nil, _secret, _marker), do: {:ok, nil, 0}

  defp redact_column(value, secret, marker) do
    with {:ok, decoded} <- decode_changes(value),
         {:ok, redacted, count} <- redact_json(decoded, secret, marker) do
      {:ok, if(count == 0, do: nil, else: Jason.encode!(redacted)), count}
    end
  end

  defp decode_changes(changes) when is_binary(changes), do: Jason.decode(changes)
  defp decode_changes(changes) when is_map(changes) or is_list(changes), do: {:ok, changes}
  defp decode_changes(_changes), do: {:error, :invalid_history}

  defp redact_json(value, secret, marker) when is_binary(value) do
    parts = String.split(value, secret)
    count = length(parts) - 1
    {:ok, Enum.join(parts, marker), count}
  end

  defp redact_json(value, secret, marker) when is_map(value) do
    Enum.reduce_while(value, {:ok, %{}, 0}, fn entry, {:ok, result, count} ->
      case redact_json_entry(entry, result, secret, marker, count) do
        {:ok, redacted, total} -> {:cont, {:ok, redacted, total}}
        {:error, _} -> {:halt, {:error, :redaction_failed}}
      end
    end)
  end

  defp redact_json(value, secret, marker) when is_list(value) do
    Enum.reduce_while(value, {:ok, [], 0}, fn item, {:ok, result, count} ->
      case redact_json(item, secret, marker) do
        {:ok, redacted_item, item_count} ->
          {:cont, {:ok, [redacted_item | result], count + item_count}}

        {:error, _} ->
          {:halt, {:error, :redaction_failed}}
      end
    end)
    |> case do
      {:ok, result, count} -> {:ok, Enum.reverse(result), count}
      error -> error
    end
  end

  defp redact_json(value, _secret, _marker), do: {:ok, value, 0}

  defp redact_json_entry({key, item}, result, secret, marker, count) do
    {new_key, key_count} = redact_key(key, secret, marker)

    case redact_json(item, secret, marker) do
      {:ok, redacted_item, item_count} ->
        if Map.has_key?(result, new_key) do
          {:error, :redaction_failed}
        else
          {:ok, Map.put(result, new_key, redacted_item), count + key_count + item_count}
        end

      {:error, _} ->
        {:error, :redaction_failed}
    end
  end

  defp redact_key(key, secret, marker) when is_binary(key) do
    parts = String.split(key, secret)
    {Enum.join(parts, marker), length(parts) - 1}
  end

  defp redact_key(key, _secret, _marker), do: {key, 0}

  defp rewrite_all(asset_id, secret, marker, replacements, history_updates) do
    with :ok <- rewrite_revisions(asset_id, secret, marker, replacements),
         :ok <- rewrite_files(asset_id, secret, marker, replacements),
         :ok <- rewrite_filenames(asset_id, secret, marker, replacements),
         :ok <- rewrite_asset_fields(asset_id, secret, marker, replacements),
         :ok <- rewrite_access_methods(asset_id, secret, marker, replacements),
         :ok <- rewrite_prerequisites(asset_id, secret, marker, replacements) do
      rewrite_history(history_updates)
    end
  end

  defp rewrite_revisions(asset_id, secret, marker, replacements) do
    if Map.has_key?(replacements, "revisions") do
      rewrite_result(
        Repo.query(
          """
          UPDATE asset_revisions
          SET original_sha256 = COALESCE(original_sha256, content_sha256),
              content = replace(content, $1, $2),
              content_sha256 = encode(sha256(convert_to(replace(content, $1, $2), 'UTF8')), 'hex')
          WHERE asset_id = $3 AND position($1 in content) > 0
          """,
          [secret, marker, Ecto.UUID.dump!(asset_id)],
          log: false
        )
      )
    else
      :ok
    end
  end

  defp rewrite_files(asset_id, secret, marker, replacements) do
    if Map.has_key?(replacements, "files") do
      asset_id = Ecto.UUID.dump!(asset_id)

      with :ok <-
             rewrite_result(
               Repo.query(
                 """
                 UPDATE asset_artifacts
                 SET data = convert_to(replace(convert_from(data, 'UTF8'), $1, $2), 'UTF8'),
                     size_bytes = octet_length(convert_to(replace(convert_from(data, 'UTF8'), $1, $2), 'UTF8')),
                     sha256 = sha256(convert_to(replace(convert_from(data, 'UTF8'), $1, $2), 'UTF8'))
                 WHERE asset_id = $3 AND media_type = ANY($4)
                   AND position(convert_to($1, 'UTF8') in data) > 0
                 """,
                 [secret, marker, asset_id, ArtifactFile.text_media_types()],
                 log: false
               )
             ) do
        rewrite_result(
          Repo.query(
            """
            UPDATE asset_revisions r
            SET original_sha256 = COALESCE(r.original_sha256, r.content_sha256),
                content_sha256 = encode(a.sha256, 'hex')
            FROM asset_artifacts a
            WHERE a.revision_id = r.id AND r.asset_id = $1
              AND r.content_sha256 <> encode(a.sha256, 'hex')
            """,
            [asset_id],
            log: false
          )
        )
      end
    else
      :ok
    end
  end

  defp rewrite_filenames(asset_id, secret, marker, replacements) do
    with true <- Map.has_key?(replacements, "filenames"),
         {:ok, %{rows: rows}} <-
           Repo.query(
             "SELECT id, filename FROM asset_artifacts WHERE asset_id = $1 AND position($2 in filename) > 0",
             [Ecto.UUID.dump!(asset_id), secret],
             log: false
           ) do
      Enum.reduce_while(rows, :ok, &rename_row(&1, &2, secret, marker))
    else
      false -> :ok
      _ -> {:error, :redaction_failed}
    end
  end

  defp rename_row([id, name], :ok, secret, marker) do
    result =
      Repo.query(
        "UPDATE asset_artifacts SET filename = $1 WHERE id = $2",
        [ArtifactFile.redact_name(name, secret, marker), id],
        log: false
      )

    case rewrite_result(result) do
      :ok -> {:cont, :ok}
      error -> {:halt, error}
    end
  end

  defp rewrite_asset_fields(asset_id, secret, marker, replacements) do
    if Enum.any?(
         ["usage_notes", "execution_notes", "external_url"],
         &Map.has_key?(replacements, &1)
       ) do
      rewrite_result(
        Repo.query(
          """
          UPDATE assets
          SET usage_notes = replace(usage_notes, $1, $2),
              execution_notes = replace(execution_notes, $1, $2),
              external_url = replace(external_url, $1, $2)
          WHERE id = $3 AND (
            position($1 in COALESCE(usage_notes, '')) > 0 OR
            position($1 in COALESCE(execution_notes, '')) > 0 OR
            position($1 in COALESCE(external_url, '')) > 0
          )
          """,
          [secret, marker, Ecto.UUID.dump!(asset_id)],
          log: false
        )
      )
    else
      :ok
    end
  end

  defp rewrite_access_methods(asset_id, secret, marker, replacements) do
    if Map.has_key?(replacements, "access_methods") do
      rewrite_result(
        Repo.query(
          """
          UPDATE access_methods
          SET label = replace(label, $1, $2),
              url = replace(url, $1, $2),
              instructions = replace(instructions, $1, $2)
          WHERE asset_id = $3 AND (
            position($1 in COALESCE(label, '')) > 0 OR
            position($1 in COALESCE(url, '')) > 0 OR
            position($1 in COALESCE(instructions, '')) > 0
          )
          """,
          [secret, marker, Ecto.UUID.dump!(asset_id)],
          log: false
        )
      )
    else
      :ok
    end
  end

  defp rewrite_prerequisites(asset_id, secret, marker, replacements) do
    if Map.has_key?(replacements, "prerequisites") do
      rewrite_result(
        Repo.query(
          """
          UPDATE prerequisites SET description = replace(description, $1, $2)
          WHERE asset_id = $3 AND position($1 in description) > 0
          """,
          [secret, marker, Ecto.UUID.dump!(asset_id)],
          log: false
        )
      )
    else
      :ok
    end
  end

  defp rewrite_history(updates) do
    Enum.reduce_while(updates, :ok, fn {id, changes, details}, :ok ->
      case Repo.query(
             """
             UPDATE assets_versions
             SET changes = COALESCE($1::jsonb, changes), details = COALESCE($2::jsonb, details)
             WHERE id = $3
             """,
             [changes, details, id],
             log: false
           ) do
        {:ok, _} -> {:cont, :ok}
        _ -> {:halt, {:error, :redaction_failed}}
      end
    end)
  end

  defp with_redaction_flag(rewrite_fun) do
    with {:ok, previous} <- current_redaction_flag(),
         :ok <- sql_result(Repo.query("SAVEPOINT #{@redaction_savepoint}", [], log: false)) do
      case set_redaction_flag("on") do
        :ok -> run_protected_rewrites(rewrite_fun, previous)
        {:error, _} -> rollback_and_restore(previous)
      end
    else
      _ -> {:error, :redaction_failed}
    end
  end

  defp run_protected_rewrites(rewrite_fun, previous) do
    result =
      try do
        rewrite_fun.()
      rescue
        _ -> {:error, :redaction_failed}
      catch
        _, _ -> {:error, :redaction_failed}
      end

    case result do
      :ok -> restore_and_release(previous)
      {:error, _} -> rollback_and_restore(previous)
      _ -> rollback_and_restore(previous)
    end
  end

  defp restore_and_release(previous) do
    with :ok <- set_redaction_flag(previous || ""),
         :ok <-
           sql_result(Repo.query("RELEASE SAVEPOINT #{@redaction_savepoint}", [], log: false)) do
      :ok
    else
      _ -> rollback_and_restore(previous)
    end
  end

  defp rollback_and_restore(previous) do
    _ = Repo.query("ROLLBACK TO SAVEPOINT #{@redaction_savepoint}", [], log: false)
    _ = set_redaction_flag(previous || "")
    _ = Repo.query("RELEASE SAVEPOINT #{@redaction_savepoint}", [], log: false)
    {:error, :redaction_failed}
  end

  defp current_redaction_flag do
    case Repo.query("SELECT current_setting('idavoll.redaction', true)", [], log: false) do
      {:ok, %{rows: [[previous]]}} -> {:ok, previous}
      _ -> {:error, :redaction_failed}
    end
  end

  defp set_redaction_flag(value) do
    sql_result(
      Repo.query(
        "SELECT set_config('idavoll.redaction', $1, true)",
        [value],
        log: false
      )
    )
  end

  defp sql_result({:ok, _}), do: :ok
  defp sql_result(_), do: {:error, :redaction_failed}
  defp rewrite_result({:ok, _}), do: :ok
  defp rewrite_result(_), do: {:error, :redaction_failed}

  defp record_redaction(asset, actor, channel, reason, hash, replacements) do
    AssetRedaction
    |> Ash.Changeset.for_create(
      :record,
      %{
        asset_id: asset.id,
        channel: channel,
        reason: reason,
        secret_sha256: hash,
        replacements: replacements
      },
      actor: actor
    )
    |> Ash.create()
  end
end
