defmodule Idavoll.Catalogue.Errors.PlatformRisk do
  @moduledoc """
  The chosen platform is prohibited and the actor has not confirmed (spec 0011, section 2).
  """
  use Splode.Error, fields: [:platform_key, :platform_name], class: :invalid

  def message(%{platform_name: name}) do
    "#{name} is a prohibited platform. The asset will be flagged for governance. " <>
      "To save anyway, confirm with confirm_platform_risk."
  end
end

# The web shows the warning panel instead of a field error.
defimpl AshPhoenix.FormData.Error, for: Idavoll.Catalogue.Errors.PlatformRisk do
  def to_form_error(_error), do: []
end
