defmodule IdavollWeb.GovernancePlatformsLive do
  @moduledoc """
  Platform administration for governance admins: status, blocking and custom platforms
  (spec 0011, sections 1 and 2).
  """
  use IdavollWeb, :live_view

  on_mount IdavollWeb.GovernanceGuard

  alias Idavoll.Accounts.User
  alias Idavoll.Catalogue

  @statuses [
    {"Allowed", "allowed"},
    {"Tolerated", "tolerated"},
    {"Under review", "review"},
    {"Prohibited", "prohibited"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    if User.governance_admin?(socket.assigns.current_scope.user) do
      {:ok,
       socket
       |> assign(:page_title, "Platforms")
       |> assign(:statuses, @statuses)
       |> assign(:add_form, to_form(%{"name" => ""}, as: :platform))
       |> load()}
    else
      {:ok,
       socket
       |> put_flash(:error, "That page does not exist.")
       |> push_navigate(to: ~p"/")}
    end
  end

  @impl true
  def handle_event("set_status", %{"id" => id, "platform" => %{"status" => status}}, socket) do
    with %{} = platform <- find(socket, id),
         {:ok, _} <-
           Catalogue.set_platform_status(
             socket.assigns.current_scope,
             platform,
             String.to_existing_atom(status)
           ) do
      {:noreply, load(socket)}
    else
      _ -> {:noreply, put_flash(socket, :error, "That platform could not be changed.")}
    end
  end

  def handle_event("toggle_blocking", %{"id" => id}, socket) do
    with %{} = platform <- find(socket, id),
         {:ok, _} <-
           Catalogue.set_platform_blocking(
             socket.assigns.current_scope,
             platform,
             not platform.block_registration
           ) do
      {:noreply, load(socket)}
    else
      _ -> {:noreply, put_flash(socket, :error, "That platform could not be changed.")}
    end
  end

  def handle_event("retire", %{"id" => id}, socket) do
    with %{} = platform <- find(socket, id),
         {:ok, _} <- Catalogue.retire_platform(socket.assigns.current_scope, platform) do
      {:noreply, socket |> put_flash(:info, "Retired. Existing assets keep it.") |> load()}
    else
      _ -> {:noreply, put_flash(socket, :error, "That platform cannot be retired.")}
    end
  end

  def handle_event("add", %{"platform" => %{"name" => name}}, socket) do
    case Catalogue.add_platform(socket.assigns.current_scope, %{name: name}) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:add_form, to_form(%{"name" => ""}, as: :platform))
         |> load()}

      {:error, _} ->
        {:noreply,
         socket
         |> assign(:add_form, to_form(%{"name" => name}, as: :platform))
         |> put_flash(:error, "Give the platform a name that is not already in the list.")}
    end
  end

  defp load(socket) do
    {:ok, platforms} =
      Catalogue.list_platforms(socket.assigns.current_scope, include_retired: true)

    {:ok, history} = Catalogue.platform_history(socket.assigns.current_scope)
    assign(socket, platforms: platforms, history: history)
  end

  defp actor_name(nil), do: "Unknown"

  defp actor_name(id) do
    case Idavoll.Accounts.get_user(id) do
      %{display_name: name} -> name
      _ -> "Unknown"
    end
  end

  defp find(socket, id), do: Enum.find(socket.assigns.platforms, &(&1.id == id))

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:governance}>
      <.page
        id="governance-platforms-page"
        eyebrow="Governance"
        title="Platforms"
        lede="Where things are built or run. A prohibited platform flags new assets for governance and warns the owner; blocking stops the registration."
        back={~p"/governance"}
        back_label="Governance"
      >
        <ul
          id="platforms"
          class="mb-12 divide-y divide-neutral-200 border-y border-neutral-200 dark:divide-neutral-800 dark:border-neutral-800"
        >
          <li
            :for={platform <- @platforms}
            id={"platform-#{platform.id}"}
            class="flex flex-col gap-3 py-4 sm:flex-row sm:items-center sm:justify-between"
          >
            <div>
              <p class="text-base">{platform.name}</p>
              <p class="mt-1 text-2xs uppercase tracking-widest text-neutral-500">
                {if platform.builtin, do: "Built in", else: "Custom"}
                <span :if={platform.retired_at}> · Retired</span>
              </p>
            </div>
            <div :if={is_nil(platform.retired_at)} class="flex flex-wrap items-center gap-4">
              <.form
                for={to_form(%{"status" => to_string(platform.status)}, as: :platform)}
                id={"status-form-#{platform.id}"}
                phx-change="set_status"
                phx-value-id={platform.id}
              >
                <.input
                  name="platform[status]"
                  id={"status-#{platform.id}"}
                  type="select"
                  label="Status"
                  value={to_string(platform.status)}
                  options={@statuses}
                />
              </.form>
              <button
                id={"block-#{platform.id}"}
                type="button"
                phx-click="toggle_blocking"
                phx-value-id={platform.id}
                aria-pressed={to_string(platform.block_registration)}
                class={[
                  "cursor-pointer border px-3 py-2 text-xs uppercase tracking-wide transition-colors",
                  platform.block_registration &&
                    "border-red-600 bg-red-600 text-white hover:bg-red-700",
                  !platform.block_registration &&
                    "border-neutral-300 hover:bg-neutral-50 dark:border-neutral-700 dark:hover:bg-neutral-800"
                ]}
              >
                {if platform.block_registration, do: "Blocking registration", else: "Not blocking"}
              </button>
              <button
                :if={platform.key != "other"}
                id={"retire-#{platform.id}"}
                type="button"
                phx-click="retire"
                phx-value-id={platform.id}
                data-confirm="Retire this platform? It leaves the selection lists; existing assets keep it."
                class="cursor-pointer border border-red-600 px-3 py-2 text-xs uppercase tracking-wide text-red-600 transition-colors hover:bg-red-600 hover:text-white"
              >
                Retire
              </button>
            </div>
          </li>
        </ul>

        <.form for={@add_form} id="add-platform-form" phx-submit="add" class="max-w-md">
          <.input field={@add_form[:name]} label="Add a custom platform" placeholder="Acme Studio" />
          <.button variant="primary" phx-disable-with="Adding…">Add platform</.button>
        </.form>

        <section id="platform-history" class="mt-16">
          <h2 class="mb-4 text-2xs uppercase tracking-[0.25em] text-neutral-500">Recent changes</h2>
          <p :if={@history == []} class="text-sm font-light text-neutral-500">No changes yet.</p>
          <ol class="divide-y divide-neutral-200 border-y border-neutral-200 dark:divide-neutral-800 dark:border-neutral-800">
            <li
              :for={{entry, index} <- Enum.with_index(@history)}
              id={"platform-history-#{index}"}
              class="flex flex-wrap items-baseline justify-between gap-2 py-3 text-sm"
            >
              <span>
                {entry.action} · {entry.platform_name}
                <span :if={entry.summary != []} class="text-neutral-500">
                  ({Enum.join(entry.summary, ", ")})
                </span>
              </span>
              <span class="text-xs font-light text-neutral-500">
                {actor_name(entry.actor_id)} · {entry.channel || "Unknown channel"} · {Calendar.strftime(
                  entry.at,
                  "%d %b %Y, %H:%M UTC"
                )}
              </span>
            </li>
          </ol>
        </section>
      </.page>
    </Layouts.app>
    """
  end
end
