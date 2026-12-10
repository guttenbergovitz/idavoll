defmodule IdavollWeb.AssetLive do
  @moduledoc """
  An asset and how to use it. Everything the owner wrote is rendered as escaped text; snippets
  are never executed or rendered as HTML (I12, threat model T12 to T14).
  """
  use IdavollWeb, :live_view

  alias Idavoll.{Accounts, Catalogue}
  alias IdavollWeb.AssetLabels

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    case Catalogue.get_asset(socket.assigns.current_scope, id) do
      {:ok, asset} ->
        {:ok,
         socket
         |> assign(:page_title, asset.title)
         |> assign(:asset, asset)
         |> assign(:owner, Accounts.get_user(asset.owner_id))
         |> assign(:owner?, Catalogue.owner?(socket.assigns.current_scope, asset))
         |> assign(:revision, List.first(asset.revisions))
         |> assign_teams()}

      {:error, :not_found} ->
        {:ok,
         socket
         |> put_flash(:error, "That asset does not exist or is not shared with you.")
         |> push_navigate(to: ~p"/")}
    end
  end

  # Teams the owner can share with, and which of them have it now.
  defp assign_teams(%{assigns: %{owner?: true}} = socket) do
    {:ok, teams} = Accounts.list_my_teams(socket.assigns.current_scope)
    assign(socket, my_teams: teams, shared_ids: Catalogue.shared_team_ids(socket.assigns.asset))
  end

  defp assign_teams(socket), do: assign(socket, my_teams: [], shared_ids: [])

  @impl true
  def handle_event("share", params, socket) do
    scope = socket.assigns.current_scope
    team_ids = params |> Map.get("team_ids", []) |> List.wrap()

    result =
      if team_ids == [],
        do: Catalogue.make_private(scope, socket.assigns.asset),
        else: Catalogue.share(scope, socket.assigns.asset, team_ids)

    case result do
      {:ok, _} ->
        {:ok, asset} = Catalogue.get_asset(scope, socket.assigns.asset.id)

        message =
          if team_ids == [],
            do: "Now private.",
            else: "Shared. Team members can find it in Discover."

        {:noreply, socket |> assign(:asset, asset) |> assign_teams() |> put_flash(:info, message)}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "That could not be shared.")}
    end
  end

  @impl true
  # Owners can open earlier revisions (spec 0002). Others always see the current one.
  def handle_params(
        %{"revision" => number},
        _uri,
        %{assigns: %{asset: asset, owner?: true}} = socket
      ) do
    revision =
      Enum.find(asset.revisions, &(to_string(&1.number) == number)) || List.first(asset.revisions)

    {:noreply, assign(socket, :revision, revision)}
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <article id="asset" class="mx-auto max-w-4xl px-6 py-16">
        <p class="mb-6 flex flex-wrap items-center gap-3 text-2xs font-normal uppercase tracking-[0.25em] text-neutral-500">
          <span>{AssetLabels.asset_type(@asset.asset_type)}</span>
          <span class="text-neutral-300">/</span>
          <span id="asset-lifecycle">{@asset.lifecycle}</span>
          <span class="text-neutral-300">/</span>
          <span id="asset-visibility">{if @asset.visibility == :private, do: "Private", else: "Shared"}</span>
        </p>
        <h1 id="asset-title" class="mb-4 text-4xl font-thin tracking-tight">{@asset.title}</h1>
        <p
          id="asset-summary"
          class="mb-6 max-w-2xl text-base font-light leading-relaxed text-neutral-600 dark:text-neutral-300"
        >
          {@asset.summary}
        </p>
        <p class="mb-12 flex flex-wrap items-center gap-3 text-xs font-light text-neutral-500">
          <span id="asset-owner">Owner: {@owner && @owner.display_name}</span>
          <.link
            :if={@owner? and @asset.lifecycle != :retired}
            id="edit-asset"
            navigate={~p"/assets/#{@asset.id}/edit"}
            class="inline-flex items-center gap-1 border border-neutral-900 px-2 py-0.5 text-2xs uppercase tracking-widest text-neutral-900 transition-colors hover:bg-neutral-900 hover:text-white dark:border-neutral-100 dark:text-neutral-100 dark:hover:bg-neutral-100 dark:hover:text-neutral-900"
          >
            <.icon name="lucide-pencil" class="size-3" /> Edit
          </.link>
          <span
            id="asset-not-reviewed"
            class="border border-dashed border-neutral-300 px-2 py-0.5 text-2xs uppercase tracking-widest dark:border-neutral-700"
          >
            Not reviewed
          </span>
        </p>

        <section class="grid grid-cols-1 gap-10 md:grid-cols-[1fr_16rem]">
          <div class="min-w-0 space-y-10">
            <div :if={@revision} id="asset-content">
              <div class="mb-3 flex items-center justify-between">
                <h2 class="text-2xs uppercase tracking-[0.25em] text-neutral-500">
                  Snippet · revision {@revision.number}
                </h2>
                <button
                  id="copy-content"
                  type="button"
                  phx-hook=".CopyContent"
                  data-target="asset-snippet"
                  class="inline-flex cursor-pointer items-center gap-2 border border-neutral-900 px-3 py-1.5 text-2xs uppercase tracking-widest transition-colors hover:bg-neutral-900 hover:text-white dark:border-neutral-100 dark:hover:bg-neutral-100 dark:hover:text-neutral-900"
                >
                  <.icon name="lucide-copy" class="size-3.5" /> <span data-label>Copy</span>
                </button>
              </div>
              <pre
                id="asset-snippet"
                class="max-h-[32rem] overflow-auto border border-neutral-200 bg-neutral-50 p-4 font-mono text-xs leading-relaxed whitespace-pre dark:border-neutral-800 dark:bg-neutral-950"
              >{@revision.content}</pre>
              <script :type={Phoenix.LiveView.ColocatedHook} name=".CopyContent">
                export default {
                  mounted() {
                    this.el.addEventListener("click", () => {
                      const text = document.getElementById(this.el.dataset.target).textContent
                      navigator.clipboard.writeText(text).then(() => {
                        const label = this.el.querySelector("[data-label]")
                        label.textContent = "Copied"
                        setTimeout(() => (label.textContent = "Copy"), 1500)
                      })
                    })
                  }
                }
              </script>
            </div>

            <div :if={@asset.external_url} id="asset-link">
              <h2 class="mb-3 text-2xs uppercase tracking-[0.25em] text-neutral-500">
                Where it lives
              </h2>
              <a
                href={@asset.external_url}
                target="_blank"
                rel="noopener noreferrer"
                class="inline-flex items-center gap-2 border border-neutral-900 px-4 py-2 text-xs uppercase tracking-wide transition-colors hover:bg-neutral-900 hover:text-white dark:border-neutral-100 dark:hover:bg-neutral-100 dark:hover:text-neutral-900"
              >
                <.icon name="lucide-external-link" class="size-4" /> Open
              </a>
              <span id="asset-link-host" class="ml-3 text-xs font-light text-neutral-500">
                {AssetLabels.host(@asset.external_url)}
              </span>
            </div>

            <div :if={@asset.usage_notes} id="asset-usage">
              <h2 class="mb-3 text-2xs uppercase tracking-[0.25em] text-neutral-500">
                How to use it
              </h2>
              <p class="text-sm font-light leading-relaxed whitespace-pre-line text-neutral-700 dark:text-neutral-300">
                {@asset.usage_notes}
              </p>
            </div>
          </div>

          <aside class="space-y-8 border-t border-neutral-200 pt-8 md:border-t-0 md:border-l md:pt-0 md:pl-8 dark:border-neutral-800">
            <div>
              <h2 class="mb-2 text-2xs uppercase tracking-[0.25em] text-neutral-500">Runs in</h2>
              <p class="text-sm font-light">
                {AssetLabels.environment(@asset.execution_environment)}
              </p>
            </div>
            <form
              :if={@owner? and @asset.lifecycle != :retired}
              id="share-form"
              phx-submit="share"
              class="space-y-3"
            >
              <h2 class="text-2xs uppercase tracking-[0.25em] text-neutral-500">Share with</h2>
              <p :if={@my_teams == []} class="text-sm font-light text-neutral-500">
                You are not in a team yet. <.link
                  navigate={~p"/teams"}
                  class="underline underline-offset-2"
                >See teams</.link>.
              </p>
              <label :for={t <- @my_teams} class="flex items-center gap-2 text-sm font-light">
                <input
                  type="checkbox"
                  name="team_ids[]"
                  value={t.id}
                  checked={t.id in @shared_ids}
                  id={"share-team-#{t.id}"}
                  class="size-4 accent-neutral-900 dark:accent-neutral-100"
                />
                {t.name}
              </label>
              <.button :if={@my_teams != []} class="w-full">Save sharing</.button>
              <p class="text-xs font-light text-neutral-500">Untick every team to make it private.</p>
            </form>
            <div :if={@owner? and length(@asset.revisions) > 1} id="asset-revisions">
              <h2 class="mb-2 text-2xs uppercase tracking-[0.25em] text-neutral-500">Revisions</h2>
              <ul class="space-y-1 text-sm font-light">
                <li :for={r <- @asset.revisions}>
                  <.link
                    id={"revision-#{r.number}"}
                    patch={~p"/assets/#{@asset.id}?revision=#{r.number}"}
                    aria-current={@revision && @revision.number == r.number && "true"}
                    class={[
                      "flex justify-between gap-4 hover:underline",
                      @revision && @revision.number == r.number &&
                        "text-neutral-900 dark:text-neutral-100",
                      !(@revision && @revision.number == r.number) && "text-neutral-500"
                    ]}
                  >
                    <span>Revision {r.number}</span>
                    <span>{Calendar.strftime(r.inserted_at, "%d %b %Y")}</span>
                  </.link>
                </li>
              </ul>
            </div>
            <div id="asset-prerequisites">
              <h2 class="mb-2 text-2xs uppercase tracking-[0.25em] text-neutral-500">
                You will need
              </h2>
              <p :if={@asset.prerequisites == []} class="text-sm font-light text-neutral-500">
                Nothing listed.
              </p>
              <ul class="space-y-1 text-sm font-light">
                <li :for={p <- @asset.prerequisites}>— {p.description}</li>
              </ul>
            </div>
          </aside>
        </section>
      </article>
    </Layouts.app>
    """
  end
end
