import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/idavoll start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :idavoll, IdavollWeb.Endpoint, server: true
end

config :idavoll, IdavollWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

# OpenID Connect sign-in (ADR 0003). Enabled when issuer, client id and secret are set.
if issuer = System.get_env("OIDC_ISSUER") do
  allowed_domains =
    System.get_env("OIDC_ALLOWED_DOMAINS", "")
    |> String.split(",", trim: true)
    |> Enum.map(&(&1 |> String.trim() |> String.downcase()))

  # Off unless asked for: with an empty allowlist every account at the provider would become a
  # member (security review 0001, F3). The open combination is refused in production.
  auto_provision = System.get_env("OIDC_AUTO_PROVISION", "false") in ~w(true 1)

  if config_env() == :prod and auto_provision and allowed_domains == [] do
    raise """
    OIDC_AUTO_PROVISION is on and OIDC_ALLOWED_DOMAINS is empty: anyone with an account at the
    identity provider could sign in and become a member. Set OIDC_ALLOWED_DOMAINS to your
    organisation's email domains, or turn OIDC_AUTO_PROVISION off.
    """
  end

  config :idavoll,
    oidc: %{
      issuer: issuer,
      client_id: System.fetch_env!("OIDC_CLIENT_ID"),
      client_secret: System.fetch_env!("OIDC_CLIENT_SECRET"),
      provider_label: System.get_env("OIDC_PROVIDER_LABEL", "single sign-on"),
      allowed_domains: allowed_domains,
      auto_provision: auto_provision,
      # Only for providers that issue organisation-managed emails and omit email_verified
      # (for example Microsoft Entra ID with tenant accounts). Security review 0001, F1.
      trust_email: System.get_env("OIDC_TRUST_EMAIL", "false") in ~w(true 1)
    }
end

# Reverse proxies whose X-Forwarded-For is believed (bead idavoll-2be.32): addresses or CIDR
# ranges, comma separated. Leave empty when Idavoll is reached directly.
config :idavoll,
  trusted_proxies:
    System.get_env("TRUSTED_PROXIES", "")
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)

if admins = System.get_env("IDAVOLL_BOOTSTRAP_ADMINS") do
  config :idavoll,
    bootstrap_admins:
      admins
      |> String.split(",", trim: true)
      |> Enum.map(&(&1 |> String.trim() |> String.downcase()))
end

if config_env() == :dev do
  # Reload browser tabs when matching files change.
  config :idavoll, IdavollWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/idavoll_web/router\.ex$"E,
        ~r"lib/idavoll_web/(controllers|live|components)/.*\.(ex|heex)$"E
      ]
    ]
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :idavoll, Idavoll.Repo,
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: 4,
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"

  oauth2_signing_secret =
    System.get_env("OAUTH2_SIGNING_SECRET") ||
      raise "environment variable OAUTH2_SIGNING_SECRET is missing (at least 32 bytes)"

  if byte_size(oauth2_signing_secret) < 32 do
    raise "OAUTH2_SIGNING_SECRET must be at least 32 bytes"
  end

  config :idavoll, :oauth2_signing_secret, oauth2_signing_secret

  config :idavoll, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :idavoll, IdavollWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :idavoll, IdavollWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :idavoll, IdavollWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.
end
