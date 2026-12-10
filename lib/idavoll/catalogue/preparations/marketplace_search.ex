defmodule Idavoll.Catalogue.Preparations.MarketplaceSearch do
  @moduledoc """
  Search for the marketplace: words in the title or summary, optional asset type, newest first.

  ponytail: ILIKE per word. Ceiling: no ranking, typos or synonyms, slow beyond tens of
  thousands of assets. Upgrade path: PostgreSQL full-text search (domain model, section 7).
  """
  use Ash.Resource.Preparation

  require Ash.Query

  @limit 60

  @impl true
  def prepare(query, _opts, _context) do
    query
    |> filter_words(Ash.Query.get_argument(query, :query))
    |> filter_type(Ash.Query.get_argument(query, :asset_type))
    |> Ash.Query.sort(updated_at: :desc)
    |> Ash.Query.limit(@limit)
  end

  defp filter_words(query, text) when is_binary(text) do
    text
    |> String.split(~r/\s+/, trim: true)
    |> Enum.take(5)
    |> Enum.reduce(query, fn word, query ->
      pattern = "%" <> String.replace(word, ~r/[\\%_]/, "\\\\\\0") <> "%"
      Ash.Query.filter(query, ilike(title, ^pattern) or ilike(summary, ^pattern))
    end)
  end

  defp filter_words(query, _), do: query

  defp filter_type(query, type) when is_atom(type) and not is_nil(type),
    do: Ash.Query.filter(query, asset_type == ^type)

  defp filter_type(query, _), do: query
end
