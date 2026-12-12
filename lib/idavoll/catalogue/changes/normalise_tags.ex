defmodule Idavoll.Catalogue.Changes.NormaliseTags do
  @moduledoc """
  Tags as the owner typed them become a clean list (spec 0014, section 2): trimmed, lower case,
  spaces as `-`, only letters, digits and `-`, no duplicates. Each must then be 2 to 30
  characters, and an asset has at most ten. The database repeats the count limit.
  """
  use Ash.Resource.Change

  @max_tags 10
  @min_length 2
  @max_length 30

  def max_tags, do: @max_tags

  @impl true
  def change(changeset, _opts, _context) do
    if Ash.Changeset.changing_attribute?(changeset, :tags) do
      raw = Ash.Changeset.get_attribute(changeset, :tags)
      tags = normalise(raw)

      # The secret scan reads what the owner typed: cleaning lowers the case a key pattern needs.
      changeset =
        changeset
        |> Ash.Changeset.force_change_attribute(:tags, tags)
        |> Ash.Changeset.set_context(%{raw_tags: raw})

      cond do
        length(tags) > @max_tags ->
          Ash.Changeset.add_error(changeset,
            field: :tags,
            message: "use at most #{@max_tags} tags"
          )

        Enum.any?(tags, &(String.length(&1) < @min_length or String.length(&1) > @max_length)) ->
          Ash.Changeset.add_error(changeset,
            field: :tags,
            message: "each tag needs #{@min_length} to #{@max_length} letters or digits"
          )

        true ->
          changeset
      end
    else
      changeset
    end
  end

  @doc "The clean form of a list of tags, or of a comma-separated string."
  def normalise(nil), do: []
  def normalise(text) when is_binary(text), do: text |> String.split(",") |> normalise()

  def normalise(tags) when is_list(tags) do
    tags
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&clean/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  defp clean(tag) do
    tag
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/\s+/u, "-")
    |> String.replace(~r/[^\p{L}\p{N}-]/u, "")
    |> String.replace(~r/-+/, "-")
    |> String.trim("-")
  end
end
