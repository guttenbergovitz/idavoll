defmodule Idavoll.Catalogue.Errors.PlatformBlocked do
  @moduledoc """
  The chosen platform is prohibited and governance has blocked registration on it (spec 0011,
  section 2). A confirmation does not help.
  """
  use Splode.Error, fields: [:platform_key, :platform_name], class: :invalid

  def message(%{platform_name: name}) do
    "registering on #{name} is blocked by your governance team. Nothing was saved. " <>
      "Choose another platform or ask governance."
  end
end

defimpl AshPhoenix.FormData.Error, for: Idavoll.Catalogue.Errors.PlatformBlocked do
  def to_form_error(error), do: [{:platform_id, Exception.message(error), []}]
end
