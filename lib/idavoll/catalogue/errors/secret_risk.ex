defmodule Idavoll.Catalogue.Errors.SecretRisk do
  @moduledoc """
  The input looks like it contains a credential and the actor has not confirmed (spec 0009).
  Carries field and pattern names only, never the matched text.
  """
  use Splode.Error, fields: [:hits], class: :invalid

  def message(%{hits: hits}) do
    "this looks like it contains a secret (#{describe(hits)}). " <>
      "Revoke the key at its provider; removing it here does not make it safe. " <>
      "To save anyway, confirm with confirm_secret_risk."
  end

  @doc "Human-readable list such as `content: aws_access_key_id`."
  def describe(hits), do: Enum.map_join(hits, ", ", fn {field, name} -> "#{field}: #{name}" end)
end

# The web shows the warning panel instead of a field error.
defimpl AshPhoenix.FormData.Error, for: Idavoll.Catalogue.Errors.SecretRisk do
  def to_form_error(_error), do: []
end
