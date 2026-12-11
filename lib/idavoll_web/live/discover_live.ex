defmodule IdavollWeb.DiscoverLive do
  @moduledoc "The internal marketplace: shared assets the user can see (spec 0003)."
  use IdavollWeb, :live_view

  alias Idavoll.{Accounts, Catalogue, Usage}
  alias IdavollWeb.AssetLabels

  @types Map.new(Idavoll.Catalogue.Asset.asset_types(), &{Atom.to_string(&1), &1})

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, :page_title, "Discover")}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    query = params |> Map.get("q", "") |> String.slice(0, 100)
    type = Map.get(@types, params["type"])

    sort = if params["sort"] == "popular", do: "popular", else: "newest"

    {:ok, assets} =
      Catalogue.search_marketplace(socket.assigns.current_scope, %{query: query, asset_type: type})

    taken = Usage.taken(Enum.map(assets, & &1.id))
    assets = sort_assets(assets, taken, sort)

    owners =
      assets
      |> Enum.map(& &1.owner_id)
      |> Enum.uniq()
      |> Accounts.list_users_by_ids()
      |> Map.new(&{&1.id, &1})

    {:noreply,
     socket
     |> assign(
       :form,
       to_form(%{"q" => query, "type" => params["type"] || "", "sort" => sort}, as: :search)
     )
     |> assign(:taken, taken)
     |> assign(:count, length(assets))
     |> assign(:owners, owners)
     |> assign(:filtered?, query != "" or type != nil)
     |> stream(:assets, assets, reset: true)}
  end

  @impl true
  def handle_event("search", %{"search" => search}, socket) do
    params =
      search
      |> Map.take(["q", "type", "sort"])
      |> Enum.reject(fn {key, value} -> value == "" or (key == "sort" and value == "newest") end)
      |> Map.new()

    {:noreply, push_patch(socket, to: ~p"/discover?#{params}")}
  end

  # Most taken first (opens, copies, downloads and assistant reads in 30 days), then newest.
  defp sort_assets(assets, taken, "popular"),
    do: Enum.sort_by(assets, &{-Map.get(taken, &1.id, 0), -DateTime.to_unix(&1.updated_at)})

  defp sort_assets(assets, _taken, _newest), do: assets

  defp access_label(%{access_methods: [%{kind: :copy_content} | _]}), do: {"lucide-copy", "Copy"}

  defp access_label(%{access_methods: [%{kind: :open_link} | _]}),
    do: {"lucide-external-link", "Open"}

  defp access_label(_asset), do: {"lucide-book-open", "Read how to use"}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:discover}>
      <.page
        eyebrow="Discover"
        title="What colleagues share"
        lede="Tools, scripts, prompts and apps shared with your teams. Check before you build another one."
      >
        <.form
          for={@form}
          id="discover-search"
          phx-change="search"
          phx-submit="search"
          class="mb-10 grid grid-cols-1 gap-3 sm:grid-cols-[1fr_14rem_12rem]"
        >
          <label class="sr-only" for="discover-q">Search</label>
          <div class="relative">
            <.icon
              name="lucide-search"
              class="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-neutral-400"
            />
            <input
              id="discover-q"
              name="search[q]"
              type="search"
              value={@form[:q].value}
              placeholder="receipts, weekly report, onboarding…"
              phx-debounce="300"
              autocomplete="off"
              class="w-full border border-neutral-300 bg-white py-2.5 pr-3 pl-9 text-sm font-light outline-none focus:border-neutral-900 dark:border-neutral-700 dark:bg-neutral-900 dark:focus:border-neutral-100"
            />
          </div>
          <label class="sr-only" for="discover-type">Kind</label>
          <select
            id="discover-type"
            name="search[type]"
            class="border border-neutral-300 bg-white px-3 py-2.5 text-sm font-light dark:border-neutral-700 dark:bg-neutral-900"
          >
            <option value="">All kinds</option>
            <option
              :for={{label, value} <- AssetLabels.asset_type_options()}
              value={value}
              selected={to_string(value) == @form[:type].value}
            >
              {label}
            </option>
          </select>
          <label class="sr-only" for="discover-sort">Order</label>
          <select
            id="discover-sort"
            name="search[sort]"
            class="border border-neutral-300 bg-white px-3 py-2.5 text-sm font-light dark:border-neutral-700 dark:bg-neutral-900"
          >
            <option value="newest" selected={@form[:sort].value == "newest"}>Newest</option>
            <option value="popular" selected={@form[:sort].value == "popular"}>Most taken</option>
          </select>
        </.form>

        <p :if={@count == 0} id="discover-empty" class="text-sm font-light text-neutral-500">
          <%= if @filtered? do %>
            Nothing matches. Try other words, or <.link
              navigate={~p"/assets/new"}
              class="underline underline-offset-2"
            >register it yourself</.link>.
          <% else %>
            Nothing has been shared with your teams yet. <.link
              navigate={~p"/assets/new"}
              class="underline underline-offset-2"
            >Be the first</.link>.
          <% end %>
        </p>

        <div
          id="discover-results"
          phx-update="stream"
          class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3"
        >
          <.link
            :for={{dom_id, asset} <- @streams.assets}
            id={dom_id}
            navigate={~p"/assets/#{asset.id}"}
            class="group flex flex-col gap-3 border border-neutral-200 bg-white p-6 transition-colors hover:border-neutral-400 dark:border-neutral-800 dark:bg-neutral-900 dark:hover:border-neutral-500"
          >
            <span class="text-2xs uppercase tracking-widest text-neutral-400">
              {AssetLabels.asset_type(asset.asset_type)}
            </span>
            <span class="text-base">{asset.title}</span>
            <span class="flex-1 text-sm font-light leading-relaxed text-neutral-500 dark:text-neutral-400">
              {asset.summary}
            </span>
            <span class="flex items-center justify-between gap-3 border-t border-neutral-100 pt-3 text-xs font-light text-neutral-500 dark:border-neutral-800">
              <span class="truncate">
                {owner_name(@owners, asset.owner_id)} · {Calendar.strftime(
                  asset.updated_at,
                  "%d %b %Y"
                )}
                <span
                  :if={Map.get(@taken, asset.id, 0) > 0}
                  id={"taken-#{asset.id}"}
                  title="Opens, copies, downloads and assistant reads in the last 30 days"
                >
                  · {Map.get(@taken, asset.id)} opens
                </span>
              </span>
              <% {icon, label} = access_label(asset) %>
              <span class="inline-flex shrink-0 items-center gap-1 text-2xs uppercase tracking-widest text-neutral-700 group-hover:text-neutral-900 dark:text-neutral-300 dark:group-hover:text-neutral-100">
                <.icon name={icon} class="size-3.5" /> {label}
              </span>
            </span>
          </.link>
        </div>
      </.page>
    </Layouts.app>
    """
  end

  defp owner_name(owners, id), do: (owners[id] && owners[id].display_name) || "Unknown"
end
