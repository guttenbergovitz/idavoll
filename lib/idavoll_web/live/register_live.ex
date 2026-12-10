defmodule IdavollWeb.RegisterLive do
  @moduledoc """
  Register an asset from the web: describe it, paste a snippet, or link something hosted
  elsewhere (charter Amendment 1). No repository, deployment or assistant needed.
  """
  use IdavollWeb, :live_view

  alias Idavoll.Catalogue
  alias IdavollWeb.AssetLabels

  @modes [
    %{
      id: "web_form",
      icon: "lucide-file-pen-line",
      label: "Describe it",
      hint: "A tool, bot or app, in your own words."
    },
    %{
      id: "snippet",
      icon: "lucide-code-xml",
      label: "Paste a snippet",
      hint: "A script, prompt, query or configuration."
    },
    %{
      id: "external_reference",
      icon: "lucide-link",
      label: "Link something",
      hint: "Something that runs or lives elsewhere."
    }
  ]
  @mode_ids Enum.map(@modes, & &1.id)

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Register")
     |> assign(:modes, @modes)
     |> assign(:mode, "snippet")
     |> assign(:similar, [])
     |> assign(:idempotency_key, Ecto.UUID.generate())
     |> assign_form(%{})}
  end

  @impl true
  def handle_event("mode", %{"mode" => mode}, socket) when mode in @mode_ids do
    {:noreply, socket |> assign(:mode, mode) |> assign_form(socket.assigns.form.params || %{})}
  end

  def handle_event("validate", %{"asset" => params}, socket) do
    form =
      AshPhoenix.Form.validate(
        socket.assigns.form.source,
        action_params(params, socket.assigns.mode)
      )

    {:noreply,
     socket
     |> assign(:form, to_form(form))
     |> assign(
       :similar,
       Catalogue.similar_assets(socket.assigns.current_scope, params["title"] || "")
     )}
  end

  def handle_event("save", %{"asset" => params}, socket) do
    scope = socket.assigns.current_scope
    attrs = action_params(params, socket.assigns.mode)

    case Catalogue.register_asset(scope, attrs, idempotency_key: socket.assigns.idempotency_key) do
      {:ok, asset} ->
        {:noreply, registered(socket, asset)}

      {:ok, asset, :replayed} ->
        {:noreply, registered(socket, asset)}

      {:error, _error} ->
        {:noreply,
         assign(
           socket,
           :form,
           to_form(AshPhoenix.Form.validate(socket.assigns.form.source, attrs, errors: true))
         )}
    end
  end

  defp registered(socket, asset) do
    socket
    |> put_flash(:info, "Registered. Only you can see it until you share it.")
    |> push_navigate(to: ~p"/assets/#{asset.id}")
  end

  defp assign_form(socket, params) do
    form =
      Catalogue.register_form(
        socket.assigns.current_scope,
        action_params(params, socket.assigns.mode)
      )

    assign(socket, :form, to_form(form))
  end

  # Turns form fields into register action input. Access methods follow from the chosen mode.
  # ponytail: one access method per mode and prerequisites as plain lines. Ceiling: no ordering or
  # kinds in the UI. Upgrade path: an editable list once owners ask for more than one way in.
  defp action_params(params, mode) do
    url = blank_to_nil(params["external_url"])

    access_methods =
      case {mode, url} do
        {"snippet", _} ->
          [%{"kind" => "copy_content", "label" => "Copy", "position" => 0}]

        {_, url} when is_binary(url) ->
          [%{"kind" => "open_link", "label" => "Open", "url" => url, "position" => 0}]

        _ ->
          []
      end

    prerequisites =
      (params["prerequisites_text"] || "")
      |> String.split("\n", trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.take(10)
      |> Enum.map(&%{"kind" => "other", "description" => &1})

    # Keep LiveView's "_unused_*" markers so errors only show for fields the user has touched.
    unused = for {"_unused_" <> _ = k, v} <- params, into: %{}, do: {k, v}

    params
    |> Map.take(
      ~w(title summary asset_type external_url execution_environment execution_notes usage_notes content)
    )
    |> Map.merge(unused)
    |> Map.put("registered_via", mode)
    |> Map.put("source_kind", source_kind(mode, url))
    |> Map.put("external_url", url)
    |> then(&if(mode == "snippet", do: &1, else: Map.delete(&1, "content")))
    |> Map.put("access_methods", access_methods)
    |> Map.put("prerequisites", prerequisites)
  end

  # The form decides the source representation from what the user chose; the domain validates it.
  defp source_kind("snippet", _url), do: "inline_text"
  defp source_kind(_mode, url) when is_binary(url), do: "external_url"
  defp source_kind("external_reference", _url), do: "external_url"
  defp source_kind(_mode, _url), do: "none"

  defp blank_to_nil(value) when is_binary(value),
    do: if(String.trim(value) == "", do: nil, else: String.trim(value))

  defp blank_to_nil(_), do: nil

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:register}>
      <section class="mx-auto max-w-3xl px-6 py-16">
        <p class="mb-6 text-2xs font-normal uppercase tracking-[0.25em] text-neutral-500">Register</p>
        <h1 class="mb-4 text-4xl font-thin tracking-tight">Share something you made</h1>
        <p class="mb-10 max-w-xl text-sm font-light leading-relaxed text-neutral-500 dark:text-neutral-400">
          It stays private until you share it. You need no repository, deployment or engineering skill.
        </p>

        <div class="mb-8 grid grid-cols-1 gap-px border border-neutral-200 bg-neutral-200 sm:grid-cols-3 dark:border-neutral-800 dark:bg-neutral-800">
          <button
            :for={m <- @modes}
            id={"mode-#{m.id}"}
            type="button"
            phx-click="mode"
            phx-value-mode={m.id}
            aria-pressed={to_string(@mode == m.id)}
            class={[
              "relative flex cursor-pointer flex-col gap-3 p-5 text-left transition-colors focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-neutral-900 dark:focus-visible:outline-neutral-100",
              @mode == m.id && "bg-neutral-50 dark:bg-neutral-800",
              @mode != m.id &&
                "bg-white hover:bg-neutral-50 dark:bg-neutral-900 dark:hover:bg-neutral-800/60"
            ]}
          >
            <span
              :if={@mode == m.id}
              aria-hidden="true"
              class="absolute inset-x-0 top-0 h-px bg-neutral-900 dark:bg-neutral-100"
            ></span>
            <.icon
              name={m.icon}
              class={[
                "size-5",
                @mode == m.id && "text-neutral-900 dark:text-neutral-100",
                @mode != m.id && "text-neutral-400"
              ]}
            />
            <span class="text-xs uppercase tracking-wide">{m.label}</span>
            <span class="text-xs font-light text-neutral-500">{m.hint}</span>
          </button>
        </div>

        <.form for={@form} id="register-form" phx-change="validate" phx-submit="save">
          <.input
            field={@form[:title]}
            label="Name"
            placeholder="Weekly report script"
            phx-debounce="400"
          />

          <div
            :if={@similar != []}
            id="similar-assets"
            class="-mt-2 mb-4 border-l border-neutral-300 pl-4 text-xs font-light text-neutral-500"
          >
            Similar things you can already see:
            <.link
              :for={a <- @similar}
              navigate={~p"/assets/#{a.id}"}
              class="ml-2 underline underline-offset-2"
            >{a.title}</.link>
          </div>

          <.input
            field={@form[:summary]}
            type="textarea"
            rows="2"
            label="What is it for?"
            placeholder="Builds the Monday numbers from the shared sheet"
          />
          <.input
            field={@form[:asset_type]}
            type="select"
            label="What kind of thing is it?"
            options={AssetLabels.asset_type_options()}
            prompt="Choose one"
          />

          <div :if={@mode == "snippet"}>
            <.input
              field={@form[:content]}
              type="textarea"
              rows="10"
              label="Snippet"
              class="w-full border border-neutral-300 bg-white px-3 py-2 font-mono text-xs dark:border-neutral-700 dark:bg-neutral-900"
            />
            <p
              id="secrets-warning"
              class="-mt-2 mb-4 flex items-start gap-2 text-xs font-light text-neutral-500"
            >
              <.icon name="lucide-shield-exclamation-point" class="size-4 shrink-0" />
              Do not paste passwords, API keys or personal data. People you share with can read it, and Idavoll never runs it.
            </p>
          </div>

          <.input
            field={@form[:external_url]}
            type="url"
            label={if @mode == "external_reference", do: "Link", else: "Link (optional)"}
            placeholder="https://"
          />
          <.input
            field={@form[:execution_environment]}
            type="select"
            label="Where does it run?"
            options={AssetLabels.environment_options()}
          />
          <.input
            field={@form[:usage_notes]}
            type="textarea"
            rows="3"
            label="How do people use it?"
            placeholder="Open the sheet, paste the export, run the script."
          />
          <.input
            name="asset[prerequisites_text]"
            id="asset_prerequisites_text"
            type="textarea"
            rows="2"
            label="What do they need first? (one per line)"
            value={@form.params["prerequisites_text"]}
            placeholder="Python 3.11"
          />

          <div class="mt-8 flex items-center gap-4">
            <.button variant="primary" phx-disable-with="Registering…">Register</.button>
            <span class="text-xs font-light text-neutral-500">Private until you share it.</span>
          </div>
        </.form>
      </section>
    </Layouts.app>
    """
  end
end
