# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :idavoll,
  ecto_repos: [Idavoll.Repo],
  generators: [timestamp_type: :utc_datetime],
  ash_domains: [Idavoll.Accounts.AshDomain, Idavoll.Catalogue.AshDomain, Idavoll.Mcp.AshDomain],
  env: config_env(),
  # Local "sign in as" form. Only dev.exs and test.exs turn it on; the application
  # refuses to boot in :prod when it is enabled (ADR 0003, threat model T8).
  dev_sign_in: false,
  # Emails that become governance administrators when their user is first created.
  bootstrap_admins: [],
  # OIDC is configured in runtime.exs. Nil means "not configured".
  oidc: nil

# Never log secrets or OAuth values in request parameters (security review 0001, F10).
config :phoenix, :filter_parameters, [
  "password",
  "secret",
  "token",
  "code",
  "state",
  "id_token",
  "content",
  "redaction_reason"
]

config :ash,
  missed_notifications: :ignore,
  default_string_length_count: :codepoints

# Configure the endpoint
config :idavoll, IdavollWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: IdavollWeb.ErrorHTML, json: IdavollWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Idavoll.PubSub,
  live_view: [signing_salt: "fYK/XNkF"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  idavoll: [
    args:
      ~w(js/app.js js/theme.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.2",
  idavoll: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
