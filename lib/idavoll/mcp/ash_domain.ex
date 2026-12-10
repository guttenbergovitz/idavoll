defmodule Idavoll.Mcp.AshDomain do
  @moduledoc "MCP tool surface. Tools are thin wrappers over the catalogue facade (ADR 0004)."
  use Ash.Domain, extensions: [AshAi]

  authorization do
    authorize(:by_default)
  end

  resources do
    resource(Idavoll.Mcp.Tools)
  end

  tools do
    tool(:search_assets, Idavoll.Mcp.Tools, :search_assets, annotations: [read_only_hint: true])
    tool(:list_my_assets, Idavoll.Mcp.Tools, :list_my_assets, annotations: [read_only_hint: true])
    tool(:get_asset, Idavoll.Mcp.Tools, :get_asset, annotations: [read_only_hint: true])

    tool(:get_asset_content, Idavoll.Mcp.Tools, :get_asset_content,
      annotations: [read_only_hint: true]
    )

    tool(:list_my_teams, Idavoll.Mcp.Tools, :list_my_teams, annotations: [read_only_hint: true])

    tool(:register_asset, Idavoll.Mcp.Tools, :register_asset,
      annotations: [idempotent_hint: false]
    )

    tool(:update_asset, Idavoll.Mcp.Tools, :update_asset)
    tool(:share_asset, Idavoll.Mcp.Tools, :share_asset)
    tool(:retire_asset, Idavoll.Mcp.Tools, :retire_asset, annotations: [destructive_hint: true])
  end
end
