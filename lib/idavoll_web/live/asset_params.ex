defmodule IdavollWeb.AssetParams do
  @moduledoc """
  Turns the asset form fields shared by registration and editing into action input.

  ponytail: one access method per asset and prerequisites as plain lines. Ceiling: no ordering
  or kinds in the UI. Upgrade path: an editable list once owners ask for more than one way in.
  """

  @fields ~w(title summary asset_type external_url execution_environment execution_notes usage_notes platform_id category_id content_language endpoint_url auth_method data_touched)

  @doc "Common descriptive fields plus access methods and prerequisites for `source_kind`."
  def details(params, source_kind) do
    url = blank_to_nil(params["external_url"])

    params
    |> Map.take(@fields)
    |> drop_blank("platform_id")
    |> drop_blank("category_id")
    |> put_tags(params)
    |> drop_blank("endpoint_url")
    |> Map.merge(unused_markers(params))
    |> Map.put("external_url", url)
    |> Map.put("access_methods", access_methods(source_kind, url))
    |> Map.put("prerequisites", prerequisites(params["prerequisites_text"]))
  end

  @doc "Accumulates the \"Save anyway\" confirmations of the warnings shown so far."
  def confirmations(previous, params) do
    Enum.reduce(~w(confirm_secret_risk confirm_platform_risk), previous, fn key, acc ->
      if params[key] == "true", do: Map.put(acc, key, true), else: acc
    end)
  end

  @doc "Source representation chosen by the registration mode; the domain validates it (ADR 0007)."
  def source_kind("snippet", _url), do: "inline_text"
  def source_kind("upload", _url), do: "stored_artifact"
  def source_kind(_mode, url) when is_binary(url), do: "external_url"
  def source_kind("external_reference", _url), do: "external_url"
  def source_kind(_mode, _url), do: "none"

  # Split as typed; the domain cleans them, and the secret scan reads them before cleaning.
  defp put_tags(details, %{"tags_text" => text}) when is_binary(text),
    do:
      Map.put(details, "tags", text |> String.split(",") |> Enum.reject(&(String.trim(&1) == "")))

  defp put_tags(details, _params), do: details

  @doc "Tags as comma-separated text, for prefilling the edit form."
  def tags_text(tags) when is_list(tags), do: Enum.join(tags, ", ")
  def tags_text(_), do: ""

  @doc "Prerequisites as text, one per line, for prefilling the edit form."
  def prerequisites_text(prerequisites), do: Enum.map_join(prerequisites, "\n", & &1.description)

  def blank_to_nil(value) when is_binary(value),
    do: if(String.trim(value) == "", do: nil, else: String.trim(value))

  def blank_to_nil(_), do: nil

  defp drop_blank(params, key),
    do: if(blank_to_nil(params[key]) == nil, do: Map.delete(params, key), else: params)

  defp access_methods(kind, _url) when kind in ["inline_text", :inline_text],
    do: [%{"kind" => "copy_content", "label" => "Copy", "position" => 0}]

  defp access_methods(kind, _url) when kind in ["stored_artifact", :stored_artifact],
    do: [%{"kind" => "download", "label" => "Download", "position" => 0}]

  defp access_methods(_kind, url) when is_binary(url),
    do: [%{"kind" => "open_link", "label" => "Open", "url" => url, "position" => 0}]

  defp access_methods(_kind, _url), do: []

  defp prerequisites(text) do
    (text || "")
    |> String.split("\n", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.take(10)
    |> Enum.map(&%{"kind" => "other", "description" => &1})
  end

  # LiveView's "_unused_*" markers keep errors hidden on fields the user has not touched.
  defp unused_markers(params), do: for({"_unused_" <> _ = k, v} <- params, into: %{}, do: {k, v})
end
