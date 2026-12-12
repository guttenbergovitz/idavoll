defmodule Idavoll.DevSeeds do
  @moduledoc """
  Idempotent sample data for local development, run by `priv/repo/seeds.exs` (bead idavoll-2be.33).

  Everything goes through the public facades as a real person would. People are created the way
  the dev sign-in creates them; the administrator is the bootstrap administrator configured for
  dev (`:bootstrap_admins`). Never runs in production.
  """
  alias Idavoll.Accounts
  alias Idavoll.Accounts.Scope
  alias Idavoll.Catalogue

  @admin_email "admin@idavoll.local"
  @members ["alice@idavoll.local", "bob@idavoll.local"]
  @teams %{
    "Finance" => ["alice@idavoll.local", "bob@idavoll.local"],
    "Operations" => ["bob@idavoll.local"]
  }
  @token_name "Dev seeds MCP token"

  def admin_email, do: @admin_email

  @doc "Refuses unless running in dev, or in another environment with `IDAVOLL_ALLOW_SEEDS=1`. Never in prod."
  def ensure_allowed!(:prod, _allow),
    do: raise("refusing to seed in production")

  def ensure_allowed!(:dev, _allow), do: :ok
  def ensure_allowed!(_env, "1"), do: :ok

  def ensure_allowed!(env, _allow),
    do: raise("seeds are for dev only; set IDAVOLL_ALLOW_SEEDS=1 to seed #{env}")

  def run do
    admin = person!(@admin_email)

    unless admin.role == :governance_admin do
      raise "#{@admin_email} is not a governance administrator; add it to :bootstrap_admins and run again"
    end

    [alice, bob] = Enum.map(@members, &person!/1)
    admin_scope = scope(admin)

    teams = Map.new(@teams, fn {name, emails} -> {name, team!(admin_scope, name, emails)} end)

    alice_scope = scope(alice)
    bob_scope = scope(bob)
    existing = fn s -> s |> Catalogue.list_my_assets() |> elem(1) |> Map.new(&{&1.title, &1}) end
    alice_assets = existing.(alice_scope)
    bob_assets = existing.(bob_scope)

    expense =
      asset!(
        alice_scope,
        alice_assets,
        link("Expense checker", :web_app, "https://expenses.example.com", "bolt")
      )

    report =
      asset!(
        alice_scope,
        alice_assets,
        snippet("Weekly report script", :script, "print('v1')\n", "idavoll")
      )

    asset!(
      alice_scope,
      alice_assets,
      snippet("Meeting summary prompt", :prompt, "Summarise the notes below.\n", "claude")
    )

    old =
      asset!(
        alice_scope,
        alice_assets,
        snippet("Legacy export macro", :automation, "echo legacy\n", "other")
      )

    triage =
      asset!(
        bob_scope,
        bob_assets,
        snippet("Ticket triage bot prompt", :bot, "Sort tickets by urgency.\n", "chatgpt")
      )

    asset!(
      bob_scope,
      bob_assets,
      snippet("Vendor list", :dataset, "name,country\nAcme,PL\n", "idavoll")
    )

    asset!(
      bob_scope,
      bob_assets,
      snippet("Onboarding checklist", :document, "1. Laptop\n2. Accounts\n", "microsoft-copilot")
    )

    # Run once per asset: a second run finds the revisions, the share and the retirement in place.
    revise!(alice_scope, report, ["print('v2')\n", "print('v3')\n"])
    share!(alice_scope, expense, [teams["Finance"].id])
    share!(bob_scope, triage, [teams["Operations"].id])
    retire!(alice_scope, old)

    issue_token!(bob_scope)
    :ok
  end

  defp scope(user), do: Scope.for_user(user, :web, "dev-seeds")

  defp person!(email) do
    {:ok, user} = Accounts.dev_sign_in(email)
    user
  end

  defp team!(admin_scope, name, emails) do
    {:ok, teams} = Accounts.list_teams(admin_scope)

    team =
      case Enum.find(teams, &(&1.name == name)) do
        nil -> elem(Accounts.create_team(admin_scope, %{name: name}), 1)
        found -> found
      end

    {:ok, team} = Accounts.get_team(admin_scope, team.id)
    member_ids = MapSet.new(team.memberships, & &1.user_id)

    for email <- emails, not MapSet.member?(member_ids, person!(email).id) do
      {:ok, _} = Accounts.add_member(admin_scope, team.id, email)
    end

    team
  end

  defp asset!(scope, existing, %{title: title} = params) do
    case Map.fetch(existing, title) do
      {:ok, asset} -> asset
      :error -> register!(scope, params)
    end
  end

  defp register!(scope, %{platform: key} = params) do
    {:ok, platforms} = Catalogue.list_platforms(scope)
    platform = Enum.find(platforms, &(&1.key == key))

    {:ok, asset} =
      Catalogue.register_asset(
        scope,
        params |> Map.delete(:platform) |> Map.put(:platform_id, platform.id)
      )

    reload(asset, scope)
  end

  defp reload(asset, scope), do: elem(Catalogue.get_asset(scope, asset.id), 1)

  defp revise!(scope, %{revisions: revisions} = asset, contents) when length(revisions) == 1 do
    Enum.reduce(contents, asset, fn content, acc ->
      {:ok, acc} = Catalogue.replace_content(scope, acc, content)
      acc
    end)
  end

  defp revise!(_scope, asset, _contents), do: asset

  defp share!(scope, %{visibility: :private} = asset, team_ids),
    do: {:ok, _} = Catalogue.share(scope, asset, team_ids)

  defp share!(_scope, _asset, _team_ids), do: :ok

  defp retire!(scope, %{lifecycle: :experimental} = asset),
    do: {:ok, _} = Catalogue.retire_asset(scope, asset)

  defp retire!(_scope, _asset), do: :ok

  # The secret exists only at creation, so it is printed exactly once.
  defp issue_token!(scope) do
    {:ok, tokens} = Accounts.list_tokens(scope)

    if not Enum.any?(tokens, &(&1.name == @token_name)) do
      {:ok, _token, secret} =
        Accounts.issue_token(scope, %{name: @token_name, scopes: [:read, :write]})

      IO.puts("""

      MCP token for #{scope.user.email} (shown once):
        #{secret}
      Try it: curl -H "Authorization: Bearer #{secret}" http://localhost:4000/mcp
      """)
    end

    :ok
  end

  defp snippet(title, type, content, platform) do
    %{
      platform: platform,
      title: title,
      summary: "Sample #{type} for local development",
      asset_type: type,
      registered_via: :snippet,
      source_kind: :inline_text,
      content: content,
      execution_environment: environment(type),
      access_methods: [%{kind: :copy_content, label: "Copy", position: 0}]
    }
  end

  # Where a sample runs follows what it is, as the registration form does (spec 0015).
  defp environment(:script), do: :user_machine
  defp environment(type) when type in [:prompt, :bot], do: :chat_platform
  defp environment(_type), do: :none

  defp link(title, type, url, platform) do
    %{
      platform: platform,
      title: title,
      summary: "Sample #{type} for local development",
      asset_type: type,
      registered_via: :external_reference,
      source_kind: :external_url,
      external_url: url,
      execution_environment: :external_web,
      access_methods: [%{kind: :open_link, url: url, position: 0}]
    }
  end
end
