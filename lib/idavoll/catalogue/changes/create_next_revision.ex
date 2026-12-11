defmodule Idavoll.Catalogue.Changes.CreateNextRevision do
  @moduledoc """
  Stores new pasted text or an uploaded file as the next revision (spec 0002, invariant I7). The asset row is
  locked first, so two concurrent edits get consecutive numbers instead of a duplicate.
  """
  use Ash.Resource.Change

  import Ecto.Query, only: [from: 2]

  alias Idavoll.Catalogue.Revisions
  alias Idavoll.Repo

  @impl true
  def change(changeset, _opts, context) do
    changeset
    # Touch the row so the update and its history entry always happen.
    |> Ash.Changeset.force_change_attribute(:updated_at, DateTime.utc_now())
    |> Ash.Changeset.after_action(fn changeset, asset ->
      content = Ash.Changeset.get_argument(changeset, :content)
      Repo.query!("SELECT 1 FROM assets WHERE id = $1 FOR UPDATE", [Ecto.UUID.dump!(asset.id)])

      next =
        Repo.one(
          from r in "asset_revisions",
            where: r.asset_id == type(^asset.id, :binary_id),
            select: max(r.number)
        ) || 0

      case Revisions.create(
             asset,
             next + 1,
             context.actor.id,
             content,
             changeset.context[:artifact]
           ) do
        {:ok, _revision} -> {:ok, asset}
        {:error, error} -> {:error, error}
      end
    end)
  end
end
