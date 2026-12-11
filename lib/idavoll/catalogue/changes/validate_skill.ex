defmodule Idavoll.Catalogue.Changes.ValidateSkill do
  @moduledoc """
  A skill that is stored as a file must be a valid skill archive (spec 0011, section 4). The
  archive is read, never unpacked: `SkillArchive` checks the central directory and `SKILL.md`.
  When registering, a blank title or summary is filled from the front matter. The text of
  `SKILL.md` and small text files goes to the secret scan through the changeset context.
  """
  use Ash.Resource.Change

  alias Idavoll.Catalogue.SkillArchive

  @impl true
  def change(changeset, _opts, _context) do
    with :skill <- Ash.Changeset.get_attribute(changeset, :asset_type),
         %{data: data} <- changeset.context[:artifact] do
      validate(changeset, data)
    else
      _ -> changeset
    end
  end

  defp validate(changeset, data) do
    case SkillArchive.parse(data) do
      {:ok, info} ->
        changeset
        |> Ash.Changeset.set_context(%{skill_scan: SkillArchive.scan_text(data)})
        |> prefill(:title, info.name, 120)
        |> prefill(:summary, info.description, 500)

      {:error, message} ->
        Ash.Changeset.add_error(changeset, field: :file, message: message)
    end
  end

  # Only registering fills blanks; an edit never overwrites what the owner wrote.
  defp prefill(%{action_type: :create} = changeset, field, value, max) do
    if Ash.Changeset.get_attribute(changeset, field) in [nil, ""],
      do: Ash.Changeset.force_change_attribute(changeset, field, String.slice(value, 0, max)),
      else: changeset
  end

  defp prefill(changeset, _field, _value, _max), do: changeset
end
