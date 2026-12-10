defmodule Idavoll.Audit.VersionActor do
  @moduledoc """
  `AshPaperTrail` mixin that records who performed a versioned action, modelled on
  Ravner's `Ravner.Governance.VersionActor`.

  The actor is a plain Ecto `Idavoll.Accounts.User`, not an Ash resource, so
  `belongs_to_actor` cannot be used. This mixin adds `actor_id` (no foreign key, so
  history survives user removal) and fills it from the actor on the version changeset.
  Channel and request id come from `metadata` entries (see `Idavoll.Audit.Paper`).

      paper_trail do
        mixin Idavoll.Audit.VersionActor
      end
  """

  defmacro __using__(_opts) do
    quote do
      attributes do
        attribute :actor_id, :uuid do
          description("User who performed the versioned action; nil for system writes.")
          allow_nil?(true)
          public?(true)
        end
      end

      changes do
        change(unquote(__MODULE__))
      end
    end
  end

  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    actor = get_in(changeset.context, [:private, :actor])
    Ash.Changeset.force_change_attribute(changeset, :actor_id, actor_id(actor))
  end

  defp actor_id(%{id: id}) when is_binary(id), do: id
  defp actor_id(_actor), do: nil
end
