defmodule Idavoll.Catalogue.Changes.KeyFromName do
  @moduledoc "Sets the stable platform `:key` from its name when the platform is added."
  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    case Ash.Changeset.get_attribute(changeset, :name) do
      name when is_binary(name) ->
        Ash.Changeset.force_change_attribute(
          changeset,
          :key,
          Idavoll.Accounts.Changes.Slugify.slug(name)
        )

      _ ->
        changeset
    end
  end
end
