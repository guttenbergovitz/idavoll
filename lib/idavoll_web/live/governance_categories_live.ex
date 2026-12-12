defmodule IdavollWeb.GovernanceCategoriesLive do
  @moduledoc "Category administration for governance admins: add and retire (spec 0014, section 1)."
  use IdavollWeb, :live_view

  on_mount IdavollWeb.GovernanceGuard

  alias Idavoll.Accounts.User
  alias Idavoll.Catalogue

  @impl true
  def mount(_params, _session, socket) do
    if User.governance_admin?(socket.assigns.current_scope.user) do
      {:ok,
       socket
       |> assign(:page_title, "Categories")
       |> assign(:add_form, to_form(%{"name" => ""}, as: :category))
       |> load()}
    else
      {:ok,
       socket
       |> put_flash(:error, "That page does not exist.")
       |> push_navigate(to: ~p"/")}
    end
  end

  @impl true
  def handle_event("retire", %{"id" => id}, socket) do
    with %{} = category <- Enum.find(socket.assigns.categories, &(&1.id == id)),
         {:ok, _} <- Catalogue.retire_category(socket.assigns.current_scope, category) do
      {:noreply, socket |> put_flash(:info, "Retired. Existing assets keep it.") |> load()}
    else
      _ -> {:noreply, put_flash(socket, :error, "That category cannot be retired.")}
    end
  end

  def handle_event("add", %{"category" => %{"name" => name}}, socket) do
    case Catalogue.add_category(socket.assigns.current_scope, %{name: name}) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:add_form, to_form(%{"name" => ""}, as: :category))
         |> load()}

      {:error, _} ->
        {:noreply,
         socket
         |> assign(:add_form, to_form(%{"name" => name}, as: :category))
         |> put_flash(:error, "Give the category a name that is not already in the list.")}
    end
  end

  defp load(socket) do
    {:ok, categories} =
      Catalogue.list_categories(socket.assigns.current_scope, include_retired: true)

    assign(socket, :categories, categories)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:governance}>
      <.page
        id="governance-categories-page"
        eyebrow="Governance"
        title="Categories"
        lede="The area of work an asset serves. Owners choose one when they register; people filter by it in Discover. Retiring one hides it from the choice, assets that have it keep it."
        back={~p"/governance"}
        back_label="Governance"
      >
        <ul
          id="categories"
          class="mb-12 divide-y divide-neutral-200 border-y border-neutral-200 dark:divide-neutral-800 dark:border-neutral-800"
        >
          <li
            :for={category <- @categories}
            id={"category-#{category.id}"}
            class="flex flex-wrap items-center justify-between gap-3 py-4"
          >
            <div>
              <p class="text-base">{category.name}</p>
              <p class="mt-1 text-2xs uppercase tracking-widest text-neutral-500">
                {if category.builtin, do: "Built in", else: "Custom"}
                <span :if={category.retired_at}> · Retired</span>
              </p>
            </div>
            <button
              :if={is_nil(category.retired_at) and category.key != "other"}
              id={"retire-#{category.id}"}
              type="button"
              phx-click="retire"
              phx-value-id={category.id}
              data-confirm="Retire this category? It leaves the selection lists; existing assets keep it."
              class="cursor-pointer border border-red-600 px-3 py-2 text-xs uppercase tracking-wide text-red-600 transition-colors hover:bg-red-600 hover:text-white"
            >
              Retire
            </button>
          </li>
        </ul>

        <.form for={@add_form} id="add-category-form" phx-submit="add" class="max-w-md">
          <.input field={@add_form[:name]} label="Add a category" placeholder="Research" />
          <.button variant="primary" phx-disable-with="Adding…">Add category</.button>
        </.form>
      </.page>
    </Layouts.app>
    """
  end
end
