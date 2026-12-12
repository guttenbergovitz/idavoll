defmodule Idavoll.ConfigHardeningTest do
  # Reads the real config files and changes environment variables, so it runs alone.
  use ExUnit.Case, async: false

  @prod_env %{
    "DATABASE_URL" => "ecto://u:p@localhost/db",
    "SECRET_KEY_BASE" => String.duplicate("a", 64),
    "OAUTH2_SIGNING_SECRET" => String.duplicate("b", 48),
    "PHX_HOST" => "idavoll.example",
    "OIDC_ISSUER" => "https://idp.example",
    "OIDC_CLIENT_ID" => "client",
    "OIDC_CLIENT_SECRET" => "secret"
  }
  @vars ~w(OIDC_AUTO_PROVISION OIDC_ALLOWED_DOMAINS) ++ Map.keys(@prod_env)

  setup do
    saved = Map.new(@vars, &{&1, System.get_env(&1)})
    Enum.each(@vars, &System.delete_env/1)
    Enum.each(@prod_env, fn {k, v} -> System.put_env(k, v) end)

    on_exit(fn ->
      Enum.each(saved, fn
        {k, nil} -> System.delete_env(k)
        {k, v} -> System.put_env(k, v)
      end)
    end)
  end

  defp runtime(env) do
    Config.Reader.read!("config/runtime.exs", env: env, target: :host)
  end

  test "automatic provisioning is off unless asked for (review F3)" do
    assert runtime(:prod)[:idavoll][:oidc].auto_provision == false
  end

  test "production refuses open provisioning: on, with no domain allowlist (review F3)" do
    System.put_env("OIDC_AUTO_PROVISION", "true")
    assert_raise RuntimeError, ~r/OIDC_ALLOWED_DOMAINS is empty/, fn -> runtime(:prod) end
  end

  test "production accepts provisioning with an allowlist (review F3)" do
    System.put_env("OIDC_AUTO_PROVISION", "true")
    System.put_env("OIDC_ALLOWED_DOMAINS", "Corp.Example, other.example")
    oidc = runtime(:prod)[:idavoll][:oidc]
    assert oidc.auto_provision
    assert oidc.allowed_domains == ["corp.example", "other.example"]
  end

  test "force_ssl redirects every host in production (review F13)" do
    ssl =
      Config.Reader.read!("config/prod.exs", env: :prod)[:idavoll][IdavollWeb.Endpoint][
        :force_ssl
      ]

    assert ssl[:rewrite_on] == [:x_forwarded_proto]
    # A missing :exclude means Plug.SSL's default, which skips localhost and 127.0.0.1.
    assert ssl[:exclude] == []

    conn =
      Plug.Test.conn(:get, "http://localhost/")
      |> Plug.SSL.call(Plug.SSL.init(ssl))

    assert conn.status == 301
    assert Plug.Conn.get_resp_header(conn, "location") == ["https://localhost/"]
  end
end
