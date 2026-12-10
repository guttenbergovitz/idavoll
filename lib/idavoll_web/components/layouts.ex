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
      class="border-b border-neutral-200 dark:border-neutral-700 dark:bg-neutral-900"
    >
      <nav
        aria-label="Main navigation"
        class="mx-auto flex max-w-6xl items-center justify-between px-6 py-4"
      >
        <.link navigate={~p"/"} class="shrink-0 text-lg font-light uppercase tracking-[0.2em]">
          idavoll
        </.link>
        <div class="flex items-center gap-6 text-sm font-light tracking-wide">
          <.link
            :if={signed_in?(@current_scope)}
            id="nav-discover"
            navigate={~p"/discover"}
            aria-current={@active == :discover && "page"}
            class={[
              "transition-colors hover:text-neutral-900 dark:hover:text-neutral-100",
              @active == :discover && "text-neutral-900 dark:text-neutral-100",
              @active != :discover && "text-neutral-500"
            ]}
          >
            Discover
          </.link>
          <.link
            :if={signed_in?(@current_scope)}
            id="nav-my-apps"
            navigate={~p"/my-apps"}
            aria-current={@active == :my_apps && "page"}
            class={[
              "transition-colors hover:text-neutral-900 dark:hover:text-neutral-100",
              @active == :my_apps && "text-neutral-900 dark:text-neutral-100",
              @active != :my_apps && "text-neutral-500"
            ]}
          >
            My Apps
          </.link>
          <.link
            :if={signed_in?(@current_scope)}
            id="nav-register"
            navigate={~p"/assets/new"}
            aria-current={@active == :register && "page"}
            class={[
              "transition-colors hover:text-neutral-900 dark:hover:text-neutral-100",
              @active == :register && "text-neutral-900 dark:text-neutral-100",
              @active != :register && "text-neutral-500"
            ]}
          >
            Register
          </.link>
          <.link
            :if={signed_in?(@current_scope)}
            id="nav-teams"
            navigate={~p"/teams"}
            aria-current={@active == :teams && "page"}
            class={[
              "transition-colors hover:text-neutral-900 dark:hover:text-neutral-100",
              @active == :teams && "text-neutral-900 dark:text-neutral-100",
              @active != :teams && "text-neutral-500"
            ]}
          >
            My Team
          </.link>
          <.link
            id="nav-how-it-works"
            navigate={~p"/how-it-works"}
            aria-current={@active == :how_it_works && "page"}
            class={[
              "transition-colors hover:text-neutral-900 dark:hover:text-neutral-100",
              @active == :how_it_works && "text-neutral-900 dark:text-neutral-100",
              @active != :how_it_works && "text-neutral-500"
            ]}
          >
            How it works
          </.link>
          <%= if signed_in?(@current_scope) do %>
            <.link
              id="nav-user"
              navigate={~p"/tokens"}
              title="AI assistants and access tokens"
              class={[
                "hidden transition-colors hover:text-neutral-900 sm:inline dark:hover:text-neutral-100",
                @active == :tokens && "text-neutral-900 dark:text-neutral-100",
                @active != :tokens && "text-neutral-500"
              ]}
            >
              {@current_scope.user.display_name}
            </.link>
            <.link
              id="nav-sign-out"
              href={~p"/sign-out"}
              method="delete"
              class="text-neutral-500 transition-colors hover:text-neutral-900 dark:hover:text-neutral-100"
            >
              Sign out
            </.link>
          <% else %>
            <.link
              id="nav-sign-in"
              href={~p"/sign-in"}
              class="border border-neutral-900 px-3 py-1 text-xs uppercase tracking-wide transition-colors hover:bg-neutral-900 hover:text-white dark:border-neutral-100 dark:hover:bg-neutral-100 dark:hover:text-neutral-900"
            >
              Sign in
            </.link>
          <% end %>
          <%!-- Both buttons always render; the dark variant hides one. --%>
          <div class="text-neutral-400">
            <button
              id="theme-to-dark"
              type="button"
              title="Switch to dark theme"
              aria-label="Switch to dark theme"
              phx-click={JS.dispatch("phx:set-theme")}
              data-phx-theme="dark"
              class="block cursor-pointer transition-colors hover:text-neutral-700 dark:hidden"
            >
              <.icon name="hero-moon" class="block size-4" />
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
              <.icon name="hero-sun" class="block size-4" />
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

  defp signed_in?(%{user: %{}}), do: true
  defp signed_in?(_), do: false
end
