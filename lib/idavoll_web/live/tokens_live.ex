defmodule IdavollWeb.TokensLive do
  @moduledoc """
  Personal access tokens for AI assistants (ADR 0008). The secret is shown once, right after
  creation, and never again.
  """
  use IdavollWeb, :live_view

  alias Idavoll.Accounts

  @scope_help [
    read: "Search and read what you can see",
    write: "Register and update your assets",
    manage: "Ask to share or retire your assets (you confirm in Idavoll)"
  ]

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "AI assistants")
     |> assign(:scope_help, @scope_help)
     |> assign(:secret, nil)
     |> assign(
       :form,
       to_form(%{"name" => "", "scopes" => ["read", "write"], "days" => "90"}, as: :token)
     )
     |> load_tokens()}
  end

  defp load_tokens(socket) do
    {:ok, tokens} = Accounts.list_tokens(socket.assigns.current_scope)

    socket
    |> assign(:tokens, tokens)
    |> assign(:apps, Accounts.list_connected_apps(socket.assigns.current_scope))
  end

  @impl true
  def handle_event("create", %{"token" => params}, socket) do
    scopes =
      params
      |> Map.get("scopes", [])
      |> List.wrap()
      |> Enum.filter(&(&1 in ~w(read write manage)))
      |> Enum.map(&String.to_existing_atom/1)

    attrs = %{name: params["name"], scopes: scopes, expires_in_days: parse_days(params["days"])}

    case Accounts.issue_token(socket.assigns.current_scope, attrs) do
      {:ok, _token, secret} ->
        {:noreply, socket |> assign(:secret, secret) |> load_tokens()}

      {:error, _} ->
        {:noreply,
         put_flash(socket, :error, "Give the token a name and at least one permission.")}
    end
  end

  def handle_event("revoke", %{"id" => id}, socket) do
    with %{} = token <- Enum.find(socket.assigns.tokens, &(&1.id == id)),
         {:ok, _} <- Accounts.revoke_token(socket.assigns.current_scope, token) do
      {:noreply, socket |> put_flash(:info, "Token revoked.") |> load_tokens()}
    else
      _ -> {:noreply, put_flash(socket, :error, "That token cannot be revoked.")}
    end
  end

  def handle_event("disconnect", %{"id" => id}, socket) do
    case Accounts.disconnect_app(socket.assigns.current_scope, id) do
      :ok -> {:noreply, socket |> put_flash(:info, "App disconnected.") |> load_tokens()}
      _ -> {:noreply, put_flash(socket, :error, "That app cannot be disconnected.")}
    end
  end

  def handle_event("dismiss", _params, socket), do: {:noreply, assign(socket, :secret, nil)}

  defp parse_days(value) when value in ~w(30 90 365), do: String.to_integer(value)
  defp parse_days(_), do: 90

  defp status(%{revoked_at: %DateTime{}}), do: "Revoked"

  defp status(%{expires_at: expires_at}) do
    if DateTime.compare(expires_at, DateTime.utc_now()) == :gt, do: "Active", else: "Expired"
  end

  defp mcp_url, do: IdavollWeb.Endpoint.url() <> "/mcp"

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:tokens}>
      <.page
        eyebrow="AI assistants"
        title="Connect an assistant"
        lede="An access token lets an assistant such as Claude Code or Codex use Idavoll as you, over MCP. It can only see and change what you can. Everything it does is recorded under your name."
        width={:prose}
      >
        <div
          :if={@secret}
          id="token-secret"
          class="mb-12 border border-(--text-strong) p-6 "
        >
          <p class="mb-3 text-2xs uppercase tracking-[0.25em] text-(--muted)">
            Copy it now. It will not be shown again.
          </p>
          <pre
            id="token-secret-value"
            class="mb-4 overflow-x-auto bg-(--surface-muted) p-3 font-mono text-xs"
          >{@secret}</pre>
          <p class="mb-2 text-xs font-light text-(--muted)">Claude Code:</p>
          <pre
            id="token-claude-command"
            class="mb-4 overflow-x-auto bg-(--surface-muted) p-3 font-mono text-xs whitespace-pre-wrap"
          >claude mcp add --transport http idavoll {mcp_url()} --header "Authorization: Bearer {@secret}"</pre>
          <p class="mb-2 text-xs font-light text-(--muted)">
            Codex (store the token in IDAVOLL_TOKEN first):
          </p>
          <pre class="mb-4 overflow-x-auto bg-(--surface-muted) p-3 font-mono text-xs whitespace-pre-wrap">codex mcp add idavoll --url {mcp_url()} --bearer-token-env-var IDAVOLL_TOKEN</pre>
          <p class="mb-4 text-xs font-light text-(--muted)">
            Claude Desktop and claude.ai connect without a token: add {mcp_url()} as a custom connector and sign in to Idavoll.
          </p>
          <.button id="token-dismiss" phx-click="dismiss">I have copied it</.button>
        </div>

        <.form
          for={@form}
          id="token-form"
          phx-submit="create"
          class="mb-16 border border-(--border) p-6"
        >
          <.input field={@form[:name]} label="Name" placeholder="Claude Code on my laptop" required />
          <fieldset class="mb-4">
            <legend class="mb-2 text-2xs uppercase tracking-widest text-(--muted)">
              Permissions
            </legend>
            <label
              :for={{scope, help} <- @scope_help}
              class="mb-1 flex items-center gap-2 text-sm font-light"
            >
              <input
                type="checkbox"
                name="token[scopes][]"
                value={scope}
                checked={to_string(scope) in List.wrap(@form[:scopes].value)}
                id={"token-scope-#{scope}"}
                class="size-4 accent-(--text-strong)"
              />
              <span class="w-16 uppercase tracking-wide text-xs">{scope}</span>
              <span class="text-(--muted)">{help}</span>
            </label>
          </fieldset>
          <.input
            field={@form[:days]}
            type="select"
            label="Expires after"
            options={[{"30 days", "30"}, {"90 days", "90"}, {"1 year", "365"}]}
          />
          <.button variant="primary">Create token</.button>
        </.form>

        <h2 class="mb-4 text-xl font-thin tracking-tight">Your tokens</h2>
        <p :if={@tokens == []} id="tokens-empty" class="text-sm font-light text-(--muted)">
          None yet.
        </p>
        <ul
          id="tokens"
          class="divide-y divide-(--border) border-y border-(--border)"
        >
          <li
            :for={t <- @tokens}
            id={"token-#{t.id}"}
            class="flex flex-wrap items-center justify-between gap-4 py-4"
          >
            <div>
              <p class="text-sm">{t.name}</p>
              <p class="text-xs font-light text-(--muted)">
                {Enum.join(t.scopes, ", ")} · expires {Calendar.strftime(t.expires_at, "%d %b %Y")}
                <span :if={t.last_used_at}> · last used {Calendar.strftime(t.last_used_at, "%d %b %Y")}</span>
              </p>
            </div>
            <div class="flex items-center gap-4">
              <span class="border border-(--border) px-2 py-0.5 text-2xs uppercase tracking-widest text-(--muted)">
                {status(t)}
              </span>
              <button
                :if={status(t) == "Active"}
                id={"revoke-#{t.id}"}
                type="button"
                phx-click="revoke"
                phx-value-id={t.id}
                data-confirm="Revoke this token? Assistants using it stop working."
                class="cursor-pointer text-xs uppercase tracking-wide text-red-600 hover:underline"
              >
                Revoke
              </button>
            </div>
          </li>
        </ul>

        <h2 class="mt-16 mb-4 text-xl font-thin tracking-tight">Connected apps</h2>
        <p id="connected-apps-note" class="mb-4 text-sm font-light text-(--muted)">
          Apps you signed in to with Idavoll, such as Claude Desktop. Disconnecting stops them from renewing their access at once. An access token they already hold works for up to 15 minutes more.
        </p>
        <p :if={@apps == []} id="connected-apps-empty" class="text-sm font-light text-(--muted)">
          None yet.
        </p>
        <ul
          :if={@apps != []}
          id="connected-apps"
          class="divide-y divide-(--border) border-y border-(--border)"
        >
          <li
            :for={app <- @apps}
            id={"connected-app-#{app.client_id}"}
            class="flex flex-wrap items-center justify-between gap-4 py-4"
          >
            <div>
              <p class="text-sm">{app.client_name}</p>
              <p class="text-xs font-light text-(--muted)">
                {app.scope} · connected {Calendar.strftime(app.granted_at, "%d %b %Y")}
                <span :if={app.last_refreshed_at}> · last renewed {Calendar.strftime(
                  app.last_refreshed_at,
                  "%d %b %Y"
                )}</span>
              </p>
            </div>
            <button
              id={"disconnect-#{app.client_id}"}
              type="button"
              phx-click="disconnect"
              phx-value-id={app.client_id}
              data-confirm="Disconnect this app? It can no longer renew its access."
              class="cursor-pointer text-xs uppercase tracking-wide text-red-600 hover:underline"
            >
              Disconnect
            </button>
          </li>
        </ul>
      </.page>
    </Layouts.app>
    """
  end
end
