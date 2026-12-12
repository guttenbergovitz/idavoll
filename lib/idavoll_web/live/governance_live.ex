defmodule IdavollWeb.GovernanceLive do
  @moduledoc "Governance index: every asset, metadata only (spec 0006, section 1)."
  use IdavollWeb, :live_view

  on_mount IdavollWeb.GovernanceGuard

  alias Idavoll.Accounts.User
  alias Idavoll.Catalogue
  alias IdavollWeb.AssetLabels

  @impl true
  def mount(_params, _session, socket) do
    if User.governance_admin?(socket.assigns.current_scope.user) do
      {:ok,
       socket
       |> assign(:page_title, "Governance")
       |> assign(:form, to_form(%{}, as: :filters))
       |> assign(:platforms, platforms(socket))
       |> assign(:categories, categories(socket))
       |> assign(:params, %{})
       |> load(1)}
    else
      {:ok,
       socket
       |> put_flash(:error, "That page does not exist.")
       |> push_navigate(to: ~p"/")}
    end
  end

  @impl true
  def handle_event("filter", %{"filters" => params}, socket) do
    # A new filter starts again at the first page.
    {:noreply,
     socket |> assign(:form, to_form(params, as: :filters)) |> assign(:params, params) |> load(1)}
  end

  def handle_event("page", %{"page" => page}, socket) do
    case Integer.parse(page) do
      {page, ""} -> {:noreply, load(socket, page)}
      _ -> {:noreply, socket}
    end
  end

  defp load(socket, page) do
    params = socket.assigns.params

    filters = %{
      visibility: atom(params["visibility"]),
      lifecycle: atom(params["lifecycle"]),
      platform_id: blank_to_nil(params["platform_id"]),
      category_id: blank_to_nil(params["category_id"]),
      flagged: params["flagged"] == "true"
    }

    {:ok, %{assets: assets, page: page, pages: pages, total: total}} =
      Catalogue.page_governance_assets(socket.assigns.current_scope, filters, page)

    socket
    |> assign(count: total, page: page, pages: pages)
    |> stream(:assets, assets, reset: true, dom_id: &"governance-asset-#{&1.id}")
  end

  defp categories(socket) do
    {:ok, categories} =
      Catalogue.list_categories(socket.assigns.current_scope, include_retired: true)

    categories
  end

  defp platforms(socket) do
    {:ok, platforms} =
      Catalogue.list_platforms(socket.assigns.current_scope, include_retired: true)

    platforms
  end

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  defp atom("private"), do: :private
  defp atom("teams"), do: :teams
  defp atom("experimental"), do: :experimental
  defp atom("retired"), do: :retired
  defp atom(_), do: nil

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:governance}>
      <.page id="governance-page" eyebrow="Governance" title="All assets">
        <:actions>
          <.link
            id="governance-platforms-link"
            navigate={~p"/governance/platforms"}
            class="inline-flex items-center gap-2 text-xs uppercase tracking-wide underline underline-offset-4"
          >
            <.icon name="lucide-layers" class="size-4" /> Platforms
          </.link>
          <.link
            id="governance-categories-link"
            navigate={~p"/governance/categories"}
            class="inline-flex items-center gap-2 text-xs uppercase tracking-wide underline underline-offset-4"
          >
            <.icon name="lucide-folder-tree" class="size-4" /> Categories
          </.link>
          <span class="inline-flex items-center gap-2 text-xs font-light text-neutral-500">
            <.icon name="lucide-shield-check" class="size-4" /> Governance access is audited
          </span>
        </:actions>

        <.form
          for={@form}
          id="governance-filters"
          phx-change="filter"
          class="mb-8 flex flex-wrap gap-5"
        >
          <.input
            field={@form[:visibility]}
            type="select"
            label="Visibility"
            options={[{"All visibility", ""}, {"Private", "private"}, {"Shared with teams", "teams"}]}
          />
          <.input
            field={@form[:lifecycle]}
            type="select"
            label="Lifecycle"
            options={[
              {"All lifecycle states", ""},
              {"Experimental", "experimental"},
              {"Retired", "retired"}
            ]}
          />
          <.input
            field={@form[:platform_id]}
            type="select"
            label="Platform"
            options={[{"All platforms", ""} | Enum.map(@platforms, &{&1.name, &1.id})]}
          />
          <.input
            field={@form[:category_id]}
            type="select"
            label="Category"
            options={[{"All categories", ""} | Enum.map(@categories, &{&1.name, &1.id})]}
          />
          <.input
            field={@form[:flagged]}
            type="select"
            label="Flag"
            options={[{"All assets", ""}, {"Flagged: prohibited platform", "true"}]}
          />
        </.form>

        <p id="governance-count" class="mb-4 text-2xs uppercase tracking-widest text-neutral-500">
          {@count} {if @count == 1, do: "asset", else: "assets"}
        </p>

        <ul
          id="governance-assets"
          phx-update="stream"
          class="divide-y divide-neutral-200 border-y border-neutral-200 dark:divide-neutral-800 dark:border-neutral-800"
        >
          <li :if={@count == 0} id="governance-empty" class="py-8 text-sm font-light text-neutral-500">
            No assets match these filters.
          </li>
          <li :for={{dom_id, asset} <- @streams.assets} id={dom_id}>
            <.link
              navigate={~p"/governance/assets/#{asset.id}"}
              class="group flex flex-col gap-3 py-5 transition-colors hover:bg-neutral-50 sm:flex-row sm:items-center sm:justify-between sm:px-4 dark:hover:bg-neutral-800/60"
            >
              <div class="min-w-0">
                <p class="truncate text-base transition-colors group-hover:text-neutral-600 dark:group-hover:text-neutral-300">
                  {asset.title}
                </p>
                <p class="mt-1 text-2xs uppercase tracking-widest text-neutral-500">
                  {AssetLabels.asset_type(asset.asset_type)} · {asset.category.name} · {asset.platform.name}
                </p>
              </div>
              <div class="flex shrink-0 flex-wrap items-center gap-3 text-2xs uppercase tracking-widest text-neutral-500">
                <span
                  :if={asset.platform.status == :prohibited}
                  id={"flag-#{asset.id}"}
                  class="inline-flex items-center gap-1 border border-amber-600 px-2 py-1 text-amber-700 dark:border-amber-500 dark:text-amber-400"
                >
                  <.icon name="lucide-flag" class="size-3" /> Prohibited platform
                </span>
                <span class="border border-neutral-300 px-2 py-1 dark:border-neutral-700">
                  {if asset.visibility == :private, do: "Private", else: "Shared"}
                </span>
                <span class={[
                  "border px-2 py-1",
                  asset.lifecycle == :retired &&
                    "border-dashed border-neutral-300 dark:border-neutral-700",
                  asset.lifecycle != :retired && "border-neutral-200 dark:border-neutral-800"
                ]}>
                  {asset.lifecycle}
                </span>
                <time
                  datetime={DateTime.to_iso8601(asset.updated_at)}
                  class="normal-case tracking-normal"
                >
                  Updated {Calendar.strftime(asset.updated_at, "%d %b %Y")}
                </time>
              </div>
            </.link>
          </li>
        </ul>

        <nav
          :if={@pages > 1}
          id="governance-pages"
          aria-label="Pages"
          class="mt-6 flex items-center justify-between text-xs"
        >
          <button
            id="governance-previous"
            type="button"
            phx-click="page"
            phx-value-page={@page - 1}
            disabled={@page == 1}
            class="cursor-pointer uppercase tracking-widest underline underline-offset-4 disabled:cursor-default disabled:no-underline disabled:opacity-40"
          >
            Previous
          </button>
          <span id="governance-page-number" class="text-neutral-500">Page {@page} of {@pages}</span>
          <button
            id="governance-next"
            type="button"
            phx-click="page"
            phx-value-page={@page + 1}
            disabled={@page == @pages}
            class="cursor-pointer uppercase tracking-widest underline underline-offset-4 disabled:cursor-default disabled:no-underline disabled:opacity-40"
          >
            Next
          </button>
        </nav>
      </.page>
    </Layouts.app>
    """
  end
end
