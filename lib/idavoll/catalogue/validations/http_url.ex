defmodule Idavoll.Catalogue.Validations.HttpUrl do
  @moduledoc """
  Accepts only absolute `http` and `https` URLs with a host and no credentials in them
  (I9, threat model T12, T13, spec 0011 section 6).
  `javascript:`, `data:` and relative values are rejected. The database repeats the scheme check.
  """
  use Ash.Resource.Validation

  @impl true
  def validate(changeset, opts, _context) do
    attribute = Keyword.fetch!(opts, :attribute)

    case Ash.Changeset.get_attribute(changeset, attribute) do
      nil ->
        :ok

      value ->
        if valid?(value),
          do: :ok,
          else:
            {:error,
             field: attribute,
             message: "must be an http or https link without a user name or password"}
    end
  end

  def valid?(value) when is_binary(value) do
    case URI.new(value) do
      {:ok, %URI{scheme: scheme, host: host, userinfo: nil}}
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        not String.contains?(value, [" ", "\n", "\r", "\t"])

      _ ->
        false
    end
  end

  def valid?(_), do: false
end
