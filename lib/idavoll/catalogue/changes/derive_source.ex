defmodule Idavoll.Catalogue.Changes.DeriveSource do
  @moduledoc """
  Derives `source_kind` from the registration method and checks that the source data agrees (I10):
  a snippet needs content, a link needs an external URL, a described asset needs neither.
  """
  use Ash.Resource.Change

  @max_content_bytes 65_536

  @impl true
  def change(changeset, _opts, _context) do
    content = Ash.Changeset.get_argument(changeset, :content)
    url = Ash.Changeset.get_attribute(changeset, :external_url)

    case {Ash.Changeset.get_attribute(changeset, :registered_via), blank?(content), blank?(url)} do
      {:snippet, true, _} ->
        Ash.Changeset.add_error(changeset, field: :content, message: "paste the snippet to share")

      {:snippet, false, _} when byte_size(content) > @max_content_bytes ->
        Ash.Changeset.add_error(changeset, field: :content, message: "must be at most 64 KiB")

      {:snippet, false, _} ->
        Ash.Changeset.force_change_attribute(changeset, :source_kind, :inline_text)

      {:external_reference, _, true} ->
        Ash.Changeset.add_error(changeset,
          field: :external_url,
          message: "add the link to the asset"
        )

      {:external_reference, _, false} ->
        Ash.Changeset.force_change_attribute(changeset, :source_kind, :external_url)

      {_described, _, _} ->
        source = if blank?(url), do: :none, else: :external_url
        Ash.Changeset.force_change_attribute(changeset, :source_kind, source)
    end
  end

  defp blank?(value), do: not is_binary(value) or String.trim(value) == ""
end
