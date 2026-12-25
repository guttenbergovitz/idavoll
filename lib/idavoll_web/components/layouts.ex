defmodule IdavollWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use IdavollWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  attr :active, :atom, default: nil, doc: "the active navigation item"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <header
      id="app-header"
      class="border-b border-neutral-200 dark:border-neutral-800 dark:bg-neutral-900"
    >
      <nav
        aria-label="Main navigation"
        class="mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-x-8 gap-y-3 px-6 py-4"
      >
        <div class="flex flex-wrap items-center gap-x-10 gap-y-2">
          <.link
            navigate={if @current_scope, do: ~p"/discover", else: ~p"/"}
            class="shrink-0 text-lg font-light uppercase tracking-[0.2em]"
          >
            idavoll
          </.link>
          <ul class="flex items-center gap-6 text-sm font-light tracking-wide">
            <li :if={signed_in?(@current_scope)}>
              <.nav_link id="nav-discover" to={~p"/discover"} active={@active == :discover}>
                Find
              </.nav_link>
            </li>
            <li :if={signed_in?(@current_scope)}>
              <.nav_link id="nav-my-apps" to={~p"/my-apps"} active={@active == :my_apps}>
                My things
              </.nav_link>
            </li>
            <li :if={signed_in?(@current_scope)}>
              <.nav_link id="nav-teams" to={~p"/teams"} active={@active == :teams}>
                Teams
              </.nav_link>
            </li>
            <li :if={governance_admin?(@current_scope)}>
              <.nav_link id="nav-governance" to={~p"/governance"} active={@active == :governance}>
                <.icon name="lucide-shield-check" class="size-4" /> Governance
              </.nav_link>
            </li>
            <li>
              <.nav_link
                id="nav-how-it-works"
                to={~p"/how-it-works"}
                active={@active == :how_it_works}
              >
                How it works
              </.nav_link>
            </li>
          </ul>
        </div>

        <div class="flex items-center gap-5 text-sm font-light tracking-wide">
          <.button
            :if={signed_in?(@current_scope)}
            id="nav-register"
            navigate={~p"/assets/new"}
            variant="primary"
            aria-current={@active == :register && "page"}
            class="px-4! py-2!"
          >
            <.icon name="lucide-plus" class="size-4" /> Share something
          </.button>
          <%= if signed_in?(@current_scope) do %>
            <.nav_link
              id="nav-user"
              to={~p"/tokens"}
              active={@active == :tokens}
              title="AI assistants and access tokens"
              class="hidden items-center gap-2 sm:inline-flex"
            >
              <.icon name="lucide-circle-user-round" class="size-5" />
              {@current_scope.user.display_name}
            </.nav_link>
            <.link
              id="nav-sign-out"
              href={~p"/sign-out"}
              method="delete"
              title="Sign out"
              aria-label="Sign out"
              class="text-neutral-400 transition-colors hover:text-neutral-900 dark:hover:text-neutral-100"
            >
              <.icon name="lucide-log-out" class="size-5" />
            </.link>
          <% else %>
            <.button id="nav-sign-in" href={~p"/sign-in"} class="px-4! py-2!">
              Sign in
            </.button>
          <% end %>
          <%!-- Both buttons always render; the dark variant hides one. --%>
          <div class="flex items-center gap-3 text-neutral-400">
            <button
              id="theme-to-royal"
              type="button"
              title="Switch to royal theme"
              aria-label="Switch to royal theme"
              phx-click={JS.dispatch("phx:set-theme")}
              data-phx-theme="royal"
              class="block cursor-pointer transition-colors hover:text-neutral-700"
            >
              <.icon name="lucide-crown" class="block size-5" />
            </button>
            <button
              id="theme-to-dark"
              type="button"
              title="Switch to dark theme"
              aria-label="Switch to dark theme"
              phx-click={JS.dispatch("phx:set-theme")}
              data-phx-theme="dark"
              class="block cursor-pointer transition-colors hover:text-neutral-700 dark:hidden"
            >
              <.icon name="lucide-moon" class="block size-5" />
            </button>
            <button
              id="theme-to-light"
              type="button"
              title="Switch to light theme"
              aria-label="Switch to light theme"
              phx-click={JS.dispatch("phx:set-theme")}
              data-phx-theme="light"
              class="hidden cursor-pointer transition-colors hover:text-neutral-200 dark:block"
            >
              <.icon name="lucide-sun" class="block size-5" />
            </button>
          </div>
        </div>
      </nav>
    </header>

    <main class="flex-1">
      {render_slot(@inner_block)}
    </main>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title="We can't find the internet"
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        Attempting to reconnect
        <.icon name="lucide-refresh-cw" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title="Something went wrong!"
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        Attempting to reconnect
        <.icon name="lucide-refresh-cw" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :to, :string, required: true
  attr :active, :boolean, default: false
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  defp nav_link(assigns) do
    ~H"""
    <.link
      id={@id}
      navigate={@to}
      aria-current={@active && "page"}
      class={[
        "border-b py-1 transition-colors hover:text-neutral-900 dark:hover:text-neutral-100",
        @active && "border-neutral-900 text-neutral-900 dark:border-neutral-100 dark:text-neutral-100",
        !@active && "border-transparent text-neutral-500",
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </.link>
    """
  end

  defp signed_in?(%{user: %{}}), do: true
  defp signed_in?(_), do: false

  defp governance_admin?(%{user: %Idavoll.Accounts.User{} = user}),
    do: Idavoll.Accounts.User.governance_admin?(user)

  defp governance_admin?(_), do: false
end
