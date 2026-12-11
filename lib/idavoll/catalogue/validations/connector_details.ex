defmodule Idavoll.Catalogue.Validations.ConnectorDetails do
  @moduledoc """
  A connector or MCP server must say where it is, how people sign in and what data it touches
  (spec 0011, section 3). Other asset types may leave these fields empty.
  """
  use Ash.Resource.Validation

  @required [
    endpoint_url: "add the address of the connector",
    auth_method: "say how people sign in",
    data_touched: "say in plain words what data it can reach"
  ]

  @impl true
  def validate(changeset, _opts, _context) do
    if Ash.Changeset.get_attribute(changeset, :asset_type) == :mcp_server do
      errors =
        for {field, message} <- @required,
            missing?(Ash.Changeset.get_attribute(changeset, field)),
            do: [field: field, message: message]

      if errors == [], do: :ok, else: {:error, errors}
    else
      :ok
    end
  end

  defp missing?(nil), do: true
  defp missing?(value) when is_binary(value), do: String.trim(value) == ""
  defp missing?(_value), do: false
end
