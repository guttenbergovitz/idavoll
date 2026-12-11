defmodule IdavollWeb.RegisterLive do
  @moduledoc """
  Register an asset from the web: describe it, paste a snippet, or link something hosted
  elsewhere (charter Amendment 1). No repository, deployment or assistant needed.
  """
  use IdavollWeb, :live_view

  alias Idavoll.Catalogue
  alias IdavollWeb.{AssetLabels, AssetParams}
  alias IdavollWeb.SecretWarningComponents, as: SecretWarning
  import SecretWarning, only: [secret_warning: 1]
  import IdavollWeb.ArtifactComponents, only: [allow_artifact: 1, file_picker: 1]
  alias IdavollWeb.ArtifactComponents
  alias IdavollWeb.PlatformComponents
  import PlatformComponents, only: [platform_warning: 1, platform_note: 1]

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
      id: "upload",
      icon: "lucide-upload",
      label: "Upload a file",
      hint: "A document, data file, script or archive."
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
     |> assign(:secret_hits, [])
     |> assign(:platform_risk, nil)
     |> assign(:confirmed, %{})
     |> assign(:platforms, platforms(socket))
     |> assign(:file_error, nil)
     |> assign(:idempotency_key, Ecto.UUID.generate())
     |> allow_artifact()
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
     |> assign(:secret_hits, [])
     |> assign(:platform_risk, nil)
     |> assign(:confirmed, %{})
     |> assign(
       :similar,
       Catalogue.similar_assets(socket.assigns.current_scope, params["title"] || "")
     )}
  end

  def handle_event("save", %{"asset" => params}, %{assigns: %{mode: "upload"}} = socket) do
    case ArtifactComponents.read_file(socket) do
      nil -> {:noreply, assign(socket, :file_error, "Please choose a file to upload.")}
      file -> save(socket, params, %{"file" => file})
    end
  end

  def handle_event("save", %{"asset" => params}, socket), do: save(socket, params, %{})

  def handle_event("dismiss_secret_warning", _params, socket),
    do: {:noreply, assign(socket, :secret_hits, [])}

  def handle_event("dismiss_platform_warning", _params, socket),
    do: {:noreply, assign(socket, :platform_risk, nil)}

  defp save(socket, params, extra) do
    scope = socket.assigns.current_scope
    # Confirming one warning must survive the other one still being open.
    confirmed = AssetParams.confirmations(socket.assigns.confirmed, params)

    attrs =
      params
      |> action_params(socket.assigns.mode)
      |> Map.merge(extra)
      |> Map.merge(confirmed)

    case Catalogue.register_asset(scope, attrs, idempotency_key: socket.assigns.idempotency_key) do
      {:ok, asset} ->
        {:noreply, registered(socket, asset)}

      {:ok, asset, :replayed} ->
        {:noreply, registered(socket, asset)}

      {:error, error} ->
        {:noreply,
         socket
         |> assign(:confirmed, confirmed)
         |> assign(:secret_hits, SecretWarning.hits(error))
         |> assign(:platform_risk, PlatformComponents.risk(error))
         |> assign(:file_error, ArtifactComponents.file_error(error))
         |> assign(
           :form,
           to_form(
             AshPhoenix.Form.validate(
               socket.assigns.form.source,
               Map.delete(attrs, "file"),
               errors: true
             )
           )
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

  defp platforms(socket) do
    {:ok, platforms} = Catalogue.list_platforms(socket.assigns.current_scope)
    platforms
  end

  defp action_params(params, mode) do
    source_kind = AssetParams.source_kind(mode, AssetParams.blank_to_nil(params["external_url"]))

    params
    |> AssetParams.details(source_kind)
    |> Map.put("registered_via", mode)
    |> Map.put("source_kind", source_kind)
    |> then(&if(mode == "snippet", do: Map.put(&1, "content", params["content"]), else: &1))
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:register}>
      <.page
        eyebrow="Register"
        title="Share something you made"
        lede="It stays private until you share it. You need no repository, deployment or engineering skill."
        width={:prose}
      >
        <div class="mb-8 grid grid-cols-1 gap-px border border-neutral-200 bg-neutral-200 sm:grid-cols-4 dark:border-neutral-800 dark:bg-neutral-800">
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
          <.secret_warning hits={@secret_hits} name="asset[confirm_secret_risk]" />
          <.platform_warning risk={@platform_risk} name="asset[confirm_platform_risk]" />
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
              field={@form[:content_language]}
              type="select"
              label="Language"
              options={AssetLabels.language_options()}
            />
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

          <p
            :if={@mode == "upload"}
            id="skill-hint"
            class="-mt-2 mb-4 text-xs font-light text-neutral-500"
          >
            Uploading a skill? Choose "Skill" above and a .zip that contains SKILL.md. You can leave the name and the description empty, they are taken from SKILL.md.
          </p>

          <.file_picker :if={@mode == "upload"} upload={@uploads.artifact} error={@file_error} />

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
            field={@form[:platform_id]}
            value={@form.params["platform_id"]}
            type="select"
            label="Which platform is it on?"
            options={PlatformComponents.options(@platforms)}
            prompt="Not sure"
          />
          <.platform_note platform={
            PlatformComponents.selected(@platforms, @form.params["platform_id"])
          } />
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
      </.page>
    </Layouts.app>
    """
  end
end
