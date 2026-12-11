defmodule Idavoll.Catalogue.Changes.ResolvePlatform do
  @moduledoc """
  Gives an asset its platform and applies the platform rules (spec 0011, section 2).

  A missing platform on registration falls back to `other`, which goes through the same checks.
  A given or changed platform must exist and not be retired. A prohibited platform fails with `PlatformBlocked` when governance
  blocks registration, and otherwise with `PlatformRisk` until `confirm_platform_risk` is set;
  the confirmation then lands in the paper trail details as `platform_warning_confirmed`.

  Only a platform that this action sets is checked, so editing an asset that already sits on a
  prohibited platform does not ask again.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Idavoll.Catalogue.Errors.{PlatformBlocked, PlatformRisk}
  alias Idavoll.Catalogue.Platform

  @fallback_key "other"

  @impl true
  def change(changeset, _opts, _context) do
    platform_id = Ash.Changeset.get_attribute(changeset, :platform_id)

    cond do
      changeset.action_type == :create and is_nil(platform_id) ->
        id = fallback_id()

        changeset
        |> Ash.Changeset.force_change_attribute(:platform_id, id)
        |> verify(id)

      Ash.Changeset.changing_attribute?(changeset, :platform_id) ->
        verify(changeset, platform_id)

      true ->
        changeset
    end
  end

  # Checked once for the form and again inside the write transaction under a share lock, so a
  # block set in between cannot be bypassed.
  defp verify(changeset, id) do
    changeset
    |> check(Ash.get(Platform, id, authorize?: false))
    |> Ash.Changeset.before_action(fn changeset ->
      check(changeset, locked(id))
    end)
  end

  defp locked(id) do
    Platform
    |> Ash.Query.filter(id == ^id)
    |> Ash.Query.lock("FOR SHARE")
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, %Platform{} = platform} -> {:ok, platform}
      other -> other
    end
  end

  defp check(changeset, {:ok, %Platform{retired_at: nil, status: :prohibited} = platform}) do
    cond do
      platform.block_registration ->
        Ash.Changeset.add_error(
          changeset,
          PlatformBlocked.exception(platform_key: platform.key, platform_name: platform.name)
        )

      Ash.Changeset.get_argument(changeset, :confirm_platform_risk) == true ->
        put_confirmation(changeset, platform.key)

      true ->
        Ash.Changeset.add_error(
          changeset,
          PlatformRisk.exception(platform_key: platform.key, platform_name: platform.name)
        )
    end
  end

  defp check(changeset, {:ok, %Platform{retired_at: nil}}), do: changeset

  defp check(changeset, _unavailable),
    do: Ash.Changeset.add_error(changeset, field: :platform_id, message: "is not available")

  defp put_confirmation(changeset, key) do
    metadata = Map.get(changeset.context, :paper_trail_metadata, %{})

    Ash.Changeset.set_context(changeset, %{
      paper_trail_metadata:
        Map.update(
          metadata,
          :details,
          %{"platform_warning_confirmed" => key},
          &Map.put(&1, "platform_warning_confirmed", key)
        )
    })
  end

  defp fallback_id, do: Ash.get!(Platform, %{key: @fallback_key}, authorize?: false).id
end
