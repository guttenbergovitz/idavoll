defmodule Idavoll.Catalogue.Validations.SourceMatchesData do
  @moduledoc """
  The declared source representation must agree with the data sent (ADR 0007, invariant I10).
  Nothing is inferred and nothing is silently dropped.
  """
  use Ash.Resource.Validation

  @max_content_bytes 65_536

  @impl true
  def validate(changeset, _opts, _context) do
    content = Ash.Changeset.get_argument(changeset, :content)
    file = Ash.Changeset.get_argument(changeset, :file)
    url = Ash.Changeset.get_attribute(changeset, :external_url)
    kind = Ash.Changeset.get_attribute(changeset, :source_kind)

    cond do
      kind != :stored_artifact and not is_nil(file) ->
        {:error,
         field: :file, message: "a file is only accepted with source kind stored_artifact"}

      kind == :stored_artifact and is_nil(file) ->
        {:error, field: :file, message: "choose a file to upload"}

      true ->
        check(kind, present?(content), present?(url), content)
    end
  end

  defp check(:inline_text, false, _url?, _content),
    do: {:error, field: :content, message: "paste the content to share"}

  defp check(:inline_text, true, _url?, content) when byte_size(content) > @max_content_bytes,
    do: {:error, field: :content, message: "must be at most 64 KiB"}

  defp check(:inline_text, true, _url?, _content), do: :ok

  defp check(_other, true, _url?, _content),
    do:
      {:error, field: :content, message: "content is only accepted with source kind inline_text"}

  defp check(:external_url, false, false, _content),
    do: {:error, field: :external_url, message: "add the link to the asset"}

  defp check(_kind, false, _url?, _content), do: :ok

  defp present?(value), do: is_binary(value) and String.trim(value) != ""
end
