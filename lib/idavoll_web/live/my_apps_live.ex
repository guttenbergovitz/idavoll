defmodule IdavollWeb.MyAppsLive do
  @moduledoc "My things: everything the signed-in user registered, newest first (spec 0002)."
  use IdavollWeb, :live_view

  alias Idavoll.Catalogue
  alias IdavollWeb.AssetLabels

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assets} = Catalogue.list_my_assets(socket.assigns.current_scope)

    {:ok,
     socket
     |> assign(:page_title, "My things")
     |> assign(:count, length(assets))
     |> stream(:assets, assets)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:my_apps}>
      <.page eyebrow="My things" title="What you added">
        <:actions>
          <.button navigate={~p"/assets/new"} variant="primary">
            <.icon name="lucide-plus" class="size-4" /> Share something
          </.button>
        </:actions>

        <p :if={@count == 0} id="my-apps-empty" class="text-sm text-(--muted)">
          Nothing yet. <.link navigate={~p"/assets/new"} class="underline underline-offset-2">Share something you made</.link>.
        </p>

        <ul
          id="my-apps"
          phx-update="stream"
          class="list-line border-b border-(--border)"
        >
          <li :for={{dom_id, asset} <- @streams.assets} id={dom_id}>
            <.link
              navigate={~p"/assets/#{asset.id}"}
              class="group flex flex-col gap-2 py-5 transition-colors hover:bg-(--surface-muted) sm:flex-row sm:items-center sm:justify-between sm:px-4"
            >
              <div class="min-w-0">
                <p class={[
                  "truncate font-display text-lg text-(--text-strong)",
                  asset.lifecycle == :retired && "text-(--muted) line-through"
                ]}>
                  {asset.title}
                </p>
                <p class="truncate text-sm text-(--muted)">{asset.summary}</p>
              </div>
              <div class="flex shrink-0 items-center gap-3 text-2xs uppercase tracking-widest text-(--muted)">
                <span>{AssetLabels.asset_type(asset.asset_type)}</span>
                <span class="border border-(--border) px-2 py-0.5">
                  {if asset.visibility == :private, do: "Private", else: "Shared"}
                </span>
                <span
                  :if={asset.lifecycle == :retired}
                  class="border border-dashed border-(--border) px-2 py-0.5"
                >
                  Retired
                </span>
                <span class="normal-case tracking-normal">
                  {Calendar.strftime(asset.updated_at, "%d %b %Y")}
                </span>
              </div>
            </.link>
          </li>
        </ul>
      </.page>
    </Layouts.app>
    """
  end
end
