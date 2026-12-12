defmodule Idavoll.Catalogue.Changes.ScanForSecrets do
  @moduledoc """
  Warns about credential-like text inside the action itself, so the web and MCP cannot bypass
  it (spec 0009). Without `confirm_secret_risk` the action fails with `SecretRisk`; with it the
  paper trail version records the field and pattern names, never the values.

  Only text that this action sets is scanned, so older text is not flagged again on each edit.
  """
  use Ash.Resource.Change

  alias Idavoll.Catalogue.Errors.SecretRisk
  alias Idavoll.Catalogue.SecretScan

  @attributes [
    :title,
    :summary,
    :usage_notes,
    :execution_notes,
    :external_url,
    :endpoint_url,
    :data_touched,
    :tags
  ]
  @nested %{access_methods: ~w(label url instructions)a, prerequisites: ~w(description)a}

  @impl true
  def change(changeset, _opts, _context) do
    case SecretScan.scan(texts(changeset)) do
      [] -> changeset
      hits -> handle_hits(changeset, hits)
    end
  end

  defp handle_hits(changeset, hits) do
    if Ash.Changeset.get_argument(changeset, :confirm_secret_risk) == true do
      metadata = Map.get(changeset.context, :paper_trail_metadata, %{})

      confirmed =
        Enum.map(hits, fn {field, name} ->
          %{"field" => to_string(field), "pattern" => to_string(name)}
        end)

      Ash.Changeset.set_context(changeset, %{
        paper_trail_metadata:
          Map.update(
            metadata,
            :details,
            %{"secret_warning_confirmed" => confirmed},
            &Map.put(&1, "secret_warning_confirmed", confirmed)
          )
      })
    else
      Ash.Changeset.add_error(changeset, SecretRisk.exception(hits: hits))
    end
  end

  defp texts(changeset) do
    attributes =
      for attribute <- @attributes,
          Ash.Changeset.changing_attribute?(changeset, attribute),
          into: %{},
          do: {attribute, text(Ash.Changeset.get_attribute(changeset, attribute))}

    arguments =
      for name <- [:content | Map.keys(@nested)],
          argument = Ash.Changeset.get_argument(changeset, name),
          into: %{},
          do: {name, flatten(name, argument)}

    attributes
    |> Map.merge(arguments)
    |> put_raw_tags(changeset)
    |> put_file_text(changeset)
    |> put_skill_text(changeset)
  end

  # The name is always scanned; only the bytes of text files are (spec 0010, section 2).
  defp put_file_text(texts, %{context: %{artifact: %{meta: meta, data: data}}}) do
    texts = Map.put(texts, :filename, meta.filename)
    if meta.text?, do: Map.put(texts, :file, data), else: texts
  end

  defp put_file_text(texts, _changeset), do: texts

  # SKILL.md and the small text files of a skill archive (spec 0011, section 4).
  defp put_skill_text(texts, %{context: %{skill_scan: text}}) when text != "",
    do: Map.put(texts, :file, text)

  defp put_skill_text(texts, _changeset), do: texts

  defp put_raw_tags(%{tags: _} = texts, %{context: %{raw_tags: raw}}) when is_list(raw),
    do: Map.put(texts, :tags, text(Enum.filter(raw, &is_binary/1)))

  defp put_raw_tags(texts, _changeset), do: texts

  # Tags are a list; the scan reads text.
  defp text(list) when is_list(list), do: Enum.join(list, " ")
  defp text(value), do: value

  defp flatten(name, items) when is_list(items) do
    keys = Map.fetch!(@nested, name)

    for item <- items, key <- keys, is_map(item), text = field(item, key), is_binary(text) do
      text
    end
    |> Enum.join("\n")
  end

  defp flatten(_name, text), do: text

  defp field(map, key), do: Map.get(map, key) || Map.get(map, to_string(key))
end
