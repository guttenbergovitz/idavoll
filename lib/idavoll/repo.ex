defmodule Idavoll.Repo do
  use Ecto.Repo,
    otp_app: :idavoll,
    adapter: Ecto.Adapters.Postgres
end
