defmodule IdavollWeb.MyAppsLive do
  @moduledoc "My Apps: everything the signed-in user registered, newest first (spec 0002)."
  use IdavollWeb, :live_view

  alias Idavoll.Catalogue
  alias IdavollWeb.AssetLabels

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assets} = Catalogue.list_my_assets(socket.assigns.current_scope)

    {:ok,
     socket
     |> assign(:page_title, "My Apps")
     |> assign(:count, length(assets))
     |> stream(:assets, assets)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:my_apps}>
      <section class="mx-auto max-w-6xl px-6 py-16">
        <div class="mb-12 flex flex-wrap items-end justify-between gap-6">
          <div>
            <p class="mb-6 text-2xs font-normal uppercase tracking-[0.25em] text-neutral-500">
              My Apps
            </p>
            <h1 class="text-4xl font-thin tracking-tight">What you registered</h1>
          </div>
          <.button navigate={~p"/assets/new"} variant="primary">
            <.icon name="lucide-plus" class="size-4" /> Register
          </.button>
        </div>

        <p :if={@count == 0} id="my-apps-empty" class="text-sm font-light text-neutral-500">
          Nothing yet. <.link navigate={~p"/assets/new"} class="underline underline-offset-2">Register something you made</.link>.
        </p>

        <ul
          id="my-apps"
          phx-update="stream"
          class="divide-y divide-neutral-200 border-y border-neutral-200 dark:divide-neutral-800 dark:border-neutral-800"
        >
          <li :for={{dom_id, asset} <- @streams.assets} id={dom_id}>
            <.link
              navigate={~p"/assets/#{asset.id}"}
              class="group flex flex-col gap-2 py-5 transition-colors hover:bg-neutral-50 sm:flex-row sm:items-center sm:justify-between sm:px-4 dark:hover:bg-neutral-800/60"
            >
              <div class="min-w-0">
                <p class={[
                  "truncate text-base",
                  asset.lifecycle == :retired && "text-neutral-400 line-through"
                ]}>
                  {asset.title}
                </p>
                <p class="truncate text-sm font-light text-neutral-500">{asset.summary}</p>
              </div>
              <div class="flex shrink-0 items-center gap-3 text-2xs uppercase tracking-widest text-neutral-500">
                <span>{AssetLabels.asset_type(asset.asset_type)}</span>
                <span class="border border-neutral-300 px-2 py-0.5 dark:border-neutral-700">
                  {if asset.visibility == :private, do: "Private", else: "Shared"}
                </span>
                <span
                  :if={asset.lifecycle == :retired}
                  class="border border-dashed border-neutral-300 px-2 py-0.5 dark:border-neutral-700"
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
      </section>
    </Layouts.app>
    """
  end
end
