defmodule Idavoll.Catalogue.Changes.SetShares do
  @moduledoc """
  Replaces the teams an asset is shared with (spec 0003). The owner may only share with teams
  they belong to. The team ids are recorded in the asset's history entry.
  """
  use Ash.Resource.Change

  import Ecto.Query, only: [from: 2]

  alias Idavoll.Catalogue.AssetShare
  alias Idavoll.Repo

  @impl true
  def change(changeset, opts, context) do
    private? = Keyword.get(opts, :private, false)

    team_ids =
      if private?,
        do: [],
        else: Ash.Changeset.get_argument(changeset, :team_ids) |> Enum.uniq()

    actor_id = context.actor.id

    cond do
      not private? and team_ids == [] ->
        Ash.Changeset.add_error(changeset, field: :team_ids, message: "choose at least one team")

      not member_of_all?(actor_id, team_ids) ->
        Ash.Changeset.add_error(changeset,
          field: :team_ids,
          message: "you can only share with your own teams"
        )

      true ->
        metadata = Map.get(changeset.context, :paper_trail_metadata, %{})

        changeset
        |> Ash.Changeset.force_change_attribute(
          :visibility,
          if(team_ids == [], do: :private, else: :teams)
        )
        |> Ash.Changeset.force_change_attribute(:updated_at, DateTime.utc_now())
        |> Ash.Changeset.set_context(%{
          paper_trail_metadata:
            Map.update(
              metadata,
              :details,
              %{"team_ids" => team_ids},
              &Map.put(&1, "team_ids", team_ids)
            )
        })
        |> Ash.Changeset.after_action(fn _changeset, asset ->
          replace_shares(asset, team_ids, actor_id)
        end)
    end
  end

  defp member_of_all?(_actor_id, []), do: true

  defp member_of_all?(actor_id, team_ids) do
    count =
      Repo.aggregate(
        from(m in "team_memberships",
          where:
            m.user_id == type(^actor_id, :binary_id) and
              m.team_id in type(^team_ids, {:array, :binary_id})
        ),
        :count
      )

    count == length(team_ids)
  end

  defp replace_shares(asset, team_ids, actor_id) do
    Repo.delete_all(from s in "asset_shares", where: s.asset_id == type(^asset.id, :binary_id))

    Enum.reduce_while(team_ids, {:ok, asset}, fn team_id, acc ->
      AssetShare
      |> Ash.Changeset.for_create(:create, %{
        asset_id: asset.id,
        team_id: team_id,
        shared_by_id: actor_id
      })
      # Child rows of an action the asset policy has already authorised.
      |> Ash.create(authorize?: false)
      |> case do
        {:ok, _} -> {:cont, acc}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
  end
end
