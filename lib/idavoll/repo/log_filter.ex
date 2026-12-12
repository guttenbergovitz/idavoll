defmodule Idavoll.Repo.LogFilter do
  @moduledoc """
  Keeps OAuth rows out of the debug query log (bead idavoll-2be.31, threat model 7a O8). The
  OAuth tables are read and written by `ash_authentication_oauth2_server`, so `log: false`
  cannot be set on those queries. Instead this `:logger` filter drops Ecto query lines that
  touch an OAuth table. Production logs at `:info` and never prints queries anyway.
  """

  @oauth ~r/\boauth_(clients|consents|refresh_tokens|authorization_codes)\b/

  def install,
    do: :logger.add_primary_filter(__MODULE__, {&__MODULE__.filter/2, []})

  @doc false
  def filter(%{meta: %{mfa: {Ecto.Adapters.SQL, _, _}}, msg: {:string, text}}, _extra) do
    if Regex.match?(@oauth, IO.chardata_to_string(text)), do: :stop, else: :ignore
  end

  def filter(_event, _extra), do: :ignore
end
