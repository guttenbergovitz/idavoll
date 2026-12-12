defmodule Idavoll.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  # The supervision root starts both layers, so it sits above them in its own boundary.
  use Boundary, top_level?: true, deps: [Idavoll, IdavollWeb]
  use Application

  @impl true
  def start(_type, _args) do
    Idavoll.Accounts.check_dev_sign_in!(
      Application.get_env(:idavoll, :env),
      Application.get_env(:idavoll, :dev_sign_in, false)
    )

    # Fails the boot on an unreadable TRUSTED_PROXIES entry rather than on the first request.
    IdavollWeb.Plugs.ClientIp.configure!()
    Idavoll.Repo.LogFilter.install()

    children = [
      IdavollWeb.Telemetry,
      Idavoll.Repo,
      {DNSCluster, query: Application.get_env(:idavoll, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Idavoll.PubSub},
      Idavoll.RateLimiter,
      Idavoll.Accounts.OidcCache,
      {AshAuthentication.Oauth2Server.Supervisor, otp_app: :idavoll},
      # Start a worker by calling: Idavoll.Worker.start_link(arg)
      # {Idavoll.Worker, arg},
      # Start to serve requests, typically the last entry
      IdavollWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Idavoll.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    IdavollWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
