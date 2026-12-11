defmodule IdavollWeb.ConnectorComponents do
  @moduledoc """
  The form fields and the page panel of a connector or MCP server (spec 0011, section 3):
  its address, how people sign in and what data it can reach. Everything is shown as escaped text.
  """
  use IdavollWeb, :html

  alias IdavollWeb.AssetLabels

  @doc "True when the form describes a connector, from its chosen kind or its asset type."
  def connector_form?(kind, form) do
    kind == "connector" or form[:asset_type].value in [:mcp_server, "mcp_server"]
  end

  attr :form, :map, required: true

  def connector_fields(assigns) do
    ~H"""
    <div id="connector-fields">
      <.input
        field={@form[:endpoint_url]}
        type="url"
        label="Connector address"
        placeholder="https://tools.example.org/mcp"
      />
      <.input
        field={@form[:auth_method]}
        type="select"
        label="How do people sign in?"
        options={AssetLabels.auth_options()}
        prompt="Choose one"
      />
      <.input
        field={@form[:data_touched]}
        type="textarea"
        rows="2"
        label="What data can it reach?"
        placeholder="Reads the shared sales sheet. Cannot change anything."
      />
    </div>
    """
  end

  attr :asset, :map, required: true

  def connector_panel(assigns) do
    ~H"""
    <section id="connector" aria-labelledby="connector-title">
      <h2 id="connector-title" class="mb-3 text-2xs uppercase tracking-[0.25em] text-neutral-500">
        Connector
      </h2>
      <dl class="grid grid-cols-[8rem_1fr] gap-x-4 gap-y-2 text-sm font-light">
        <dt class="text-neutral-500">Address</dt>
        <dd id="connector-endpoint" class="break-all font-mono text-xs">{@asset.endpoint_url}</dd>
        <dt class="text-neutral-500">Sign-in</dt>
        <dd id="connector-auth">{AssetLabels.auth(@asset.auth_method)}</dd>
        <dt class="text-neutral-500">Data it can reach</dt>
        <dd id="connector-data" class="whitespace-pre-line">{@asset.data_touched}</dd>
      </dl>
    </section>
    """
  end
end
