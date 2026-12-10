defmodule Idavoll.Repo do
  use AshPostgres.Repo,
    otp_app: :idavoll,
    adapter: Ecto.Adapters.Postgres

  @impl true
  def installed_extensions, do: ["ash-functions", "citext"]

  @impl true
  def min_pg_version, do: %Version{major: 17, minor: 0, patch: 0}

  @impl true
  def prefer_transaction?, do: true
end
