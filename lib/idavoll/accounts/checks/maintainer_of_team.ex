defmodule Idavoll.Accounts.Checks.MaintainerOfTeam do
  @moduledoc """
  Passes when the actor is a maintainer of the team named by the changeset's `team_id`.
  Used on create, where the membership row does not exist yet to filter on.
  """
  use Ash.Policy.SimpleCheck

  import Ecto.Query

  @impl true
  def describe(_opts), do: "actor is a maintainer of the team"

  @impl true
  def match?(%{id: actor_id}, %{changeset: %Ash.Changeset{} = changeset}, _opts) do
    case Ash.Changeset.get_attribute(changeset, :team_id) do
      nil ->
        false

      team_id ->
        Idavoll.Repo.exists?(
          from m in "team_memberships",
            where:
              m.team_id == type(^team_id, :binary_id) and
                m.user_id == type(^actor_id, :binary_id) and m.role == "maintainer"
        )
    end
  end

  def match?(_actor, _context, _opts), do: false
end
