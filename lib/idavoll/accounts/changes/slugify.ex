defmodule Idavoll.Accounts.Changes.Slugify do
  @moduledoc "Sets `:slug` from `:name` when the name changes."
  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    case Ash.Changeset.get_attribute(changeset, :name) do
      name when is_binary(name) ->
        Ash.Changeset.force_change_attribute(changeset, :slug, slug(name))

      _ ->
        changeset
    end
  end

  def slug(name) do
    name
    |> String.normalize(:nfd)
    |> String.replace(~r/[^\x00-\x7F]/u, "")
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "-")
    |> String.trim("-")
  end
end
