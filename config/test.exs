import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :idavoll, Idavoll.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  port: String.to_integer(System.get_env("IDAVOLL_DB_PORT", "5433")),
  database: "idavoll_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :idavoll, IdavollWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "Js+HAfBEnwbug5ZxM9V4Gd2R4a06USfb3hbsi/Wen2Lsr+KQOuCE4U4oq2HfKkYB",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

config :idavoll, dev_sign_in: true

config :idavoll, oauth2_signing_secret: "test-only-oauth-signing-secret-0123456789abcdef"

# Flow tests share one address; the rate-limit tests set their own limits.
config :idavoll, :oauth_rate_limits, register: 10_000, token: 10_000

# Sign-in attempts per address and minute. The rate limit test lowers it for itself.
config :idavoll, :oidc_rate_limit, 10_000
