defmodule Idavoll.MixProject do
  use Mix.Project

  def project do
    [
      app: :idavoll,
      version: "0.12.0",
      elixir: "~> 1.17",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      dialyzer: [
        plt_core_path: "priv/plts",
        plt_local_path: "priv/plts",
        plt_add_apps: [:ex_unit, :mix]
      ],
      compilers: [:boundary, :phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader]
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {Idavoll.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:phoenix, "~> 1.8.9"},
      {:phoenix_ecto, "~> 4.5"},
      {:ecto_sql, "~> 3.13"},
      {:postgrex, ">= 0.0.0"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2.0"},
      {:lazy_html, ">= 0.1.0", only: :test},
      {:esbuild, "~> 0.10", runtime: Mix.env() == :dev},
      {:tailwind, "~> 0.5", runtime: Mix.env() == :dev},
      # Lucide line icons (ISC), consumed as SVG files by assets/vendor/lucide.js
      {:lucide,
       github: "lucide-icons/lucide",
       tag: "1.89.0",
       sparse: "icons",
       app: false,
       compile: false,
       depth: 1},
      {:heroicons,
       github: "tailwindlabs/heroicons",
       tag: "v2.2.0",
       sparse: "optimized",
       app: false,
       compile: false,
       depth: 1},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:jason, "~> 1.2"},
      {:dns_cluster, "~> 0.3.1"},
      {:bandit, "~> 1.5"},
      # HTTP client for the OIDC flow (ADR 0003), as in Ravner.
      {:req, "~> 0.5"},
      # Governance domains (ADR 0006). Ash >= 3.40.1 for EEF-CVE-2026-141127 and EEF-CVE-2026-118894.
      {:ash, "~> 3.40 and >= 3.40.1"},
      {:ash_postgres, "~> 2.16"},
      {:ash_phoenix, "~> 2.3"},
      {:ash_paper_trail, "~> 0.8.1"},
      {:picosat_elixir, "~> 0.2.3"},
      # MCP server over Ash actions (ADR 0004, ADR 0008), as in Ravner but on a current release.
      {:ash_ai, "~> 1.5"},
      # OAuth 2.1 authorisation server for MCP clients (ADR 0011). Pulls in ash_authentication.
      {:ash_authentication_oauth2_server, "~> 0.5.0"},
      # Declared explicitly: tidewave (dev only) and ash_json_api (all envs) both pull it in.
      {:plug, "~> 1.18"},
      # Server-side syntax highlighting for snippets (spec 0012); classes only, so the CSP holds.
      {:makeup, "~> 1.2"},
      {:makeup_elixir, "~> 1.0"},
      {:makeup_js, "~> 0.1.0"},
      {:makeup_html, "~> 1.0"},
      # Quality gates & agentic DX (no runtime footprint)
      # Enforces the layers: web and MCP use the facades, never the Repo (bead idavoll-yx7).
      {:boundary, "~> 0.12.0", runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:sobelow, "~> 0.13", only: [:dev, :test], runtime: false},
      {:mix_audit, "~> 2.1", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:tidewave, "~> 0.5", only: :dev}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "ecto.setup", "assets.setup", "assets.build"],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"],
      "assets.setup": ["tailwind.install --if-missing", "esbuild.install --if-missing"],
      "assets.build": ["compile", "tailwind idavoll", "esbuild idavoll"],
      "assets.deploy": [
        "tailwind idavoll --minify",
        "esbuild idavoll --minify",
        "phx.digest"
      ],
      precommit: [
        "compile --warnings-as-errors",
        "deps.unlock --check-unused",
        "format --check-formatted",
        "credo --strict",
        "sobelow --config",
        "test",
        "dialyzer",
        # Known advisories in locked dependencies (0.11.0 found two only through `task audit`).
        "cmd mix hex.audit"
      ]
    ]
  end
end
