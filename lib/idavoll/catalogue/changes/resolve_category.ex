defmodule Idavoll.Catalogue.Changes.ResolveCategory do
  @moduledoc """
  Gives an asset its category (spec 0014). A registration without one gets `other`. A category
  this action sets must exist and not be retired; an asset that already has a retired category
  keeps it when other fields change.
  """
  use Ash.Resource.Change

  alias Idavoll.Catalogue.Category

  @fallback_key "other"

  @impl true
  def change(changeset, _opts, _context) do
    category_id = Ash.Changeset.get_attribute(changeset, :category_id)

    cond do
      changeset.action_type == :create and is_nil(category_id) ->
        Ash.Changeset.force_change_attribute(changeset, :category_id, fallback_id())

      Ash.Changeset.changing_attribute?(changeset, :category_id) ->
        check(changeset, category_id)

      true ->
        changeset
    end
  end

  defp check(changeset, nil),
    do: Ash.Changeset.add_error(changeset, field: :category_id, message: "choose a category")

  defp check(changeset, id) do
    case Ash.get(Category, id, authorize?: false) do
      {:ok, %Category{retired_at: nil}} -> changeset
      _ -> Ash.Changeset.add_error(changeset, field: :category_id, message: "is not available")
    end
  end

  defp fallback_id, do: Ash.get!(Category, %{key: @fallback_key}, authorize?: false).id
end
