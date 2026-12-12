defmodule IdavollWeb.DiscoverLive do
  @moduledoc "The internal marketplace: shared assets the user can see (spec 0003)."
  use IdavollWeb, :live_view

  alias Idavoll.{Accounts, Catalogue, Usage}
  alias IdavollWeb.AssetLabels

  @types Map.new(Idavoll.Catalogue.Asset.asset_types(), &{Atom.to_string(&1), &1})

  @impl true
  def mount(_params, _session, socket) do
    {:ok, categories} = Catalogue.list_categories(socket.assigns.current_scope)
    {:ok, socket |> assign(:page_title, "Find") |> assign(:categories, categories)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    query = params |> Map.get("q", "") |> String.slice(0, 100)
    type = Map.get(@types, params["type"])

    sort = if params["sort"] == "popular", do: "popular", else: "newest"
    category = Enum.find(socket.assigns.categories, &(&1.key == params["category"]))
    tag = params |> Map.get("tag", "") |> String.slice(0, 30)

    {:ok, assets} =
      Catalogue.search_marketplace(socket.assigns.current_scope, %{
        query: query,
        asset_type: type,
        category_id: category && category.id,
        tag: tag
      })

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
       to_form(
         %{
           "q" => query,
           "type" => params["type"] || "",
           "category" => (category && category.key) || "",
           "sort" => sort
         },
         as: :search
       )
     )
     |> assign(:taken, taken)
     |> assign(:count, length(assets))
     |> assign(:owners, owners)
     |> assign(:tag, tag)
     |> assign(:filtered?, query != "" or type != nil or category != nil or tag != "")
     |> stream(:assets, assets, reset: true)}
  end

  @impl true
  def handle_event("search", %{"search" => search}, socket) do
    params =
      search
      |> Map.take(["q", "type", "category", "sort"])
      |> then(&if(socket.assigns.tag != "", do: Map.put(&1, "tag", socket.assigns.tag), else: &1))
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
        eyebrow="Find"
        title="What colleagues share"
        lede="Tools, scripts, prompts and apps shared with your teams. Check before you build another one."
      >
        <:actions>
          <.button id="discover-share" variant="primary" navigate={~p"/assets/new"}>
            <.icon name="lucide-plus" class="size-4" /> Share something you made
          </.button>
        </:actions>
        <.form
          for={@form}
          id="discover-search"
          phx-change="search"
          phx-submit="search"
          class="mb-10 grid grid-cols-1 gap-3 sm:grid-cols-[1fr_12rem_12rem_10rem]"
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
          <label class="sr-only" for="discover-category">Area of work</label>
          <select
            id="discover-category"
            name="search[category]"
            class="border border-neutral-300 bg-white px-3 py-2.5 text-sm font-light dark:border-neutral-700 dark:bg-neutral-900"
          >
            <option value="">All areas</option>
            <option
              :for={c <- @categories}
              value={c.key}
              selected={c.key == @form[:category].value}
            >
              {c.name}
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

        <p
          :if={@tag != ""}
          id="discover-tag-filter"
          class="-mt-6 mb-8 flex items-center gap-3 text-sm font-light"
        >
          Tagged
          <span class="border border-neutral-300 px-2 py-0.5 text-xs dark:border-neutral-700">{@tag}</span>
          <.link
            id="clear-tag"
            patch={~p"/discover?#{Map.delete(clear_params(@form), "tag")}"}
            class="text-xs underline underline-offset-2"
          >
            Clear
          </.link>
        </p>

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
            <span
              :if={asset.tags != []}
              id={"card-tags-#{asset.id}"}
              class="flex flex-wrap gap-1.5 text-2xs text-neutral-500"
            >
              <span
                :for={tag <- Enum.take(asset.tags, 4)}
                class="border border-neutral-200 px-1.5 py-0.5 dark:border-neutral-700"
              >{tag}</span>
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

  # The current filters without the tag, for the "Clear" link.
  defp clear_params(form) do
    %{"q" => form[:q].value, "type" => form[:type].value, "category" => form[:category].value}
    |> Enum.reject(fn {_k, v} -> v in [nil, ""] end)
    |> Map.new()
    |> then(&if(form[:sort].value == "popular", do: Map.put(&1, "sort", "popular"), else: &1))
  end

  defp owner_name(owners, id), do: (owners[id] && owners[id].display_name) || "Unknown"
end
