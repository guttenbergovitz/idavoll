defmodule IdavollWeb.RegisterLive do
  @moduledoc """
  Register an asset from the web: describe it, paste a snippet, or link something hosted
  elsewhere (charter Amendment 1). No repository, deployment or assistant needed.
  """
  use IdavollWeb, :live_view

  alias Idavoll.{Accounts, Catalogue}
  alias IdavollWeb.{AssetLabels, AssetParams}
  alias IdavollWeb.SecretWarningComponents, as: SecretWarning
  import SecretWarning, only: [secret_warning: 1]
  import IdavollWeb.ArtifactComponents, only: [allow_artifact: 1, file_picker: 1]
  alias IdavollWeb.ArtifactComponents
  alias IdavollWeb.PlatformComponents
  import IdavollWeb.ConnectorComponents, only: [connector_fields: 1, connector_form?: 2]
  import PlatformComponents, only: [platform_warning: 1, platform_note: 1]
  import IdavollWeb.TagComponents, only: [category_and_tags_fields: 1]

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

  # "What is it?" in plain words (spec 0011, section 5). Each choice fixes the technical details
  # (type, how it is added, where it runs) so the form only asks what matters for it.
  @kinds [
    %{
      id: "skill",
      icon: "lucide-graduation-cap",
      label: "A skill",
      hint: "Teaches an AI assistant how to do a task. Usually a .zip file.",
      mode: "upload",
      asset_type: "skill",
      environment: "chat_platform"
    },
    %{
      id: "prompt",
      icon: "lucide-message-square-text",
      label: "A prompt",
      hint: "Text you paste into an AI assistant.",
      mode: "snippet",
      asset_type: "prompt",
      environment: "chat_platform"
    },
    %{
      id: "hosted",
      icon: "lucide-bot",
      label: "An app or agent on another platform",
      hint: "Built in Claude, ChatGPT, Gemini, Copilot or a similar tool.",
      mode: "external_reference",
      asset_type: "llm_artifact",
      environment: "chat_platform"
    },
    %{
      id: "script",
      icon: "lucide-terminal",
      label: "A script",
      hint: "Code someone runs on their own computer.",
      mode: "snippet",
      asset_type: "script",
      environment: "user_machine"
    },
    %{
      id: "connector",
      icon: "lucide-plug",
      label: "A connector",
      hint: "Lets an AI assistant reach a tool or your data.",
      mode: "web_form",
      asset_type: "mcp_server",
      environment: "external_web"
    },
    %{
      id: "other",
      icon: "lucide-shapes",
      label: "Something else",
      hint: "Choose the details yourself.",
      mode: nil,
      asset_type: nil,
      environment: nil
    }
  ]
  @kind_ids Enum.map(@kinds, & &1.id)

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Share something")
     |> assign(:modes, @modes)
     |> assign(:kinds, @kinds)
     |> assign(:kind, nil)
     |> assign(:mode, "snippet")
     |> assign(:similar, [])
     |> assign(:secret_hits, [])
     |> assign(:platform_risk, nil)
     |> assign(:confirmed, %{})
     |> assign(:platforms, platforms(socket))
     |> assign(:categories, categories(socket))
     |> assign(:tag_suggestions, Catalogue.known_tags(socket.assigns.current_scope))
     |> assign(:file_error, nil)
     |> assign(:details_open, false)
     |> assign(:share_ids, [])
     |> assign(:my_teams, my_teams(socket))
     |> assign(:idempotency_key, Ecto.UUID.generate())
     |> allow_artifact()
     |> assign_form(%{})}
  end

  @impl true
  def handle_event("mode", %{"mode" => mode}, socket) when mode in @mode_ids do
    {:noreply, socket |> assign(:mode, mode) |> assign_form(socket.assigns.form.params || %{})}
  end

  def handle_event("kind", %{"kind" => id}, socket) when id in @kind_ids do
    kind = Enum.find(@kinds, &(&1.id == id))
    mode = kind.mode || socket.assigns.mode

    params =
      (socket.assigns.form.params || %{})
      |> put_unless_nil("asset_type", kind.asset_type)
      |> put_unless_nil("execution_environment", kind.environment)

    {:noreply,
     socket
     |> assign(:kind, id)
     |> assign(:mode, mode)
     |> assign_form(params)}
  end

  def handle_event("validate", %{"asset" => params} = all, socket) do
    form =
      AshPhoenix.Form.validate(
        socket.assigns.form.source,
        action_params(params, socket.assigns.mode)
      )

    {:noreply,
     socket
     |> assign(:form, to_form(form))
     |> assign(:share_ids, share_ids(socket, all))
     |> assign(:secret_hits, [])
     |> assign(:platform_risk, nil)
     |> assign(:confirmed, %{})
     |> assign(
       :similar,
       Catalogue.similar_assets(socket.assigns.current_scope, params["title"] || "")
     )}
  end

  def handle_event("save", %{"asset" => params} = all, %{assigns: %{mode: "upload"}} = socket) do
    case ArtifactComponents.read_file(socket) do
      nil -> {:noreply, assign(socket, :file_error, "Please choose a file to upload.")}
      file -> save(socket, params, %{"file" => file}, share_ids(socket, all))
    end
  end

  def handle_event("save", %{"asset" => params} = all, socket),
    do: save(socket, params, %{}, share_ids(socket, all))

  def handle_event("toggle_details", _params, socket),
    do: {:noreply, update(socket, :details_open, &(!&1))}

  def handle_event("dismiss_secret_warning", _params, socket),
    do: {:noreply, assign(socket, :secret_hits, [])}

  def handle_event("dismiss_platform_warning", _params, socket),
    do: {:noreply, assign(socket, :platform_risk, nil)}

  defp put_unless_nil(params, _key, nil), do: params
  defp put_unless_nil(params, key, value), do: Map.put(params, key, value)

  # The chosen kind fixes type and environment; its fields are submitted as hidden inputs.
  defp guided?(kind), do: kind not in [nil, "other"]

  defp kind_def(kind), do: Enum.find(@kinds, &(&1.id == kind))

  # Only teams the person belongs to; anything else in the request is ignored.
  defp share_ids(socket, params) do
    mine = MapSet.new(socket.assigns.my_teams, & &1.id)
    for id <- List.wrap(params["share_team_ids"]), id in mine, uniq: true, do: id
  end

  defp save(socket, params, extra, team_ids) do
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
        {:noreply, registered(socket, asset, team_ids)}

      {:ok, asset, :replayed} ->
        {:noreply, registered(socket, asset, team_ids)}

      {:error, error} ->
        {:noreply,
         socket
         |> assign(:confirmed, confirmed)
         |> assign(:share_ids, team_ids)
         |> assign(:details_open, socket.assigns.details_open or details_error?(error))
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

  defp registered(socket, asset, []) do
    socket
    |> put_flash(:info, "Saved. Only you can see it until you share it.")
    |> push_navigate(to: ~p"/assets/#{asset.id}")
  end

  # ponytail: register, then share, as two audited actions (spec 0015, section 2.3). Ceiling: if
  # sharing fails the asset stays private, which is the safe side. Upgrade path: one action.
  defp registered(socket, asset, team_ids) do
    flash =
      case Catalogue.share(socket.assigns.current_scope, asset, team_ids) do
        {:ok, _} -> {:info, "Saved and shared with your team."}
        {:error, _} -> {:error, "Saved, but it could not be shared. It is private for now."}
      end

    socket
    |> put_flash(elem(flash, 0), elem(flash, 1))
    |> push_navigate(to: ~p"/assets/#{asset.id}")
  end

  # Fields under "More details" (spec 0015, section 2.4).
  @detail_fields ~w(asset_type content_language external_url execution_environment platform_id category_id tags usage_notes prerequisites)a

  defp details_error?(%{errors: errors}) when is_list(errors),
    do: Enum.any?(errors, &(Map.get(&1, :field) in @detail_fields))

  defp details_error?(_error), do: false

  defp my_teams(socket) do
    {:ok, teams} = Accounts.list_my_teams(socket.assigns.current_scope)
    teams
  end

  defp assign_form(socket, params) do
    form =
      Catalogue.register_form(
        socket.assigns.current_scope,
        action_params(params, socket.assigns.mode)
      )

    assign(socket, :form, to_form(form))
  end

  defp categories(socket) do
    {:ok, categories} = Catalogue.list_categories(socket.assigns.current_scope)
    categories
  end

  defp platforms(socket) do
    {:ok, platforms} = Catalogue.list_platforms(socket.assigns.current_scope)
    platforms
  end

  defp action_params(params, mode) do
    source_kind = AssetParams.source_kind(mode, AssetParams.blank_to_nil(params["external_url"]))

    params
    |> AssetParams.details(source_kind)
    |> default_kind()
    |> Map.put("registered_via", mode)
    |> Map.put("source_kind", source_kind)
    |> then(&if(mode == "snippet", do: Map.put(&1, "content", params["content"]), else: &1))
  end

  # "Something else" no longer has to pick a kind before saving (spec 0015, section 2.5).
  defp default_kind(%{"asset_type" => type} = attrs) when is_binary(type) and type != "",
    do: attrs

  defp default_kind(attrs), do: Map.put(attrs, "asset_type", "other")

  attr :id_prefix, :string, required: true
  attr :items, :list, required: true
  attr :selected, :string, default: nil
  attr :event, :string, required: true
  attr :param, :string, required: true
  attr :cols, :string, required: true

  defp choices(assigns) do
    ~H"""
    <div class={[
      "grid grid-cols-1 gap-px border border-neutral-200 bg-neutral-200 dark:border-neutral-800 dark:bg-neutral-800",
      @cols
    ]}>
      <button
        :for={m <- @items}
        id={"#{@id_prefix}-#{m.id}"}
        type="button"
        phx-click={@event}
        {%{"phx-value-#{@param}" => m.id}}
        aria-pressed={to_string(@selected == m.id)}
        class={[
          "relative flex cursor-pointer flex-col gap-3 p-5 text-left transition-colors focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-neutral-900 dark:focus-visible:outline-neutral-100",
          @selected == m.id && "bg-neutral-50 dark:bg-neutral-800",
          @selected != m.id &&
            "bg-white hover:bg-neutral-50 dark:bg-neutral-900 dark:hover:bg-neutral-800/60"
        ]}
      >
        <span
          :if={@selected == m.id}
          aria-hidden="true"
          class="absolute inset-x-0 top-0 h-px bg-neutral-900 dark:bg-neutral-100"
        ></span>
        <.icon
          name={m.icon}
          class={[
            "size-5",
            @selected == m.id && "text-neutral-900 dark:text-neutral-100",
            @selected != m.id && "text-neutral-400"
          ]}
        />
        <span class="text-xs uppercase tracking-wide">{m.label}</span>
        <span class="text-xs font-light text-neutral-500">{m.hint}</span>
      </button>
    </div>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:register}>
      <.page
        eyebrow="Share something"
        title="Share something you made"
        lede="Only you see it unless you choose a team. No technical knowledge needed."
        width={:prose}
      >
        <h2 id="kind-heading" class="mb-3 text-2xs uppercase tracking-[0.25em] text-neutral-500">
          What is it?
        </h2>
        <.choices
          id_prefix="kind"
          items={@kinds}
          selected={@kind}
          event="kind"
          param="kind"
          cols="sm:grid-cols-3"
        />

        <p :if={@kind == nil} id="kind-hint" class="mt-4 text-sm font-light text-neutral-500">
          Choose one to continue. The form then asks only what matters for it.
        </p>

        <%!-- Kept in the page but hidden until a choice is made, so the form is never half-filled. --%>
        <div id="register-details" hidden={@kind == nil}>
          <div :if={!guided?(@kind)} id="mode-choices" class="mt-8">
            <h2 class="mb-3 text-2xs uppercase tracking-[0.25em] text-neutral-500">
              How do you want to add it?
            </h2>
            <.choices
              id_prefix="mode"
              items={@modes}
              selected={@mode}
              event="mode"
              param="mode"
              cols="sm:grid-cols-4"
            />
          </div>

          <.form
            for={@form}
            id="register-form"
            phx-change="validate"
            phx-submit="save"
            class="mt-8"
          >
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
              label="What does it do?"
              placeholder="Builds the Monday numbers from the shared sheet"
            />
            <input
              :if={guided?(@kind)}
              type="hidden"
              name="asset[asset_type]"
              value={kind_def(@kind).asset_type}
            />
            <input
              :if={guided?(@kind)}
              type="hidden"
              name="asset[execution_environment]"
              value={kind_def(@kind).environment}
            />

            <div :if={@mode == "snippet"}>
              <.input
                field={@form[:content]}
                type="textarea"
                rows="10"
                label={if @kind == "prompt", do: "The prompt", else: "The text or code"}
                class="w-full border border-neutral-300 bg-white px-3 py-2 font-mono text-xs dark:border-neutral-700 dark:bg-neutral-900"
              />
              <p
                id="secrets-warning"
                class="-mt-2 mb-4 flex items-start gap-2 text-sm text-neutral-600 dark:text-neutral-300"
              >
                <.icon name="lucide-shield-exclamation-point" class="mt-0.5 size-4 shrink-0" />
                Do not paste passwords, API keys or personal data. People you share with can read it, and Idavoll never runs it.
              </p>
            </div>

            <p
              :if={@mode == "upload"}
              id="skill-hint"
              class="-mt-2 mb-4 text-sm text-neutral-600 dark:text-neutral-300"
            >
              <%= if @kind == "skill" do %>
                Upload one .zip file that contains a SKILL.md file. You can leave the name and the description empty, they are taken from SKILL.md.
              <% else %>
                Uploading a skill? Choose "A skill" above and a .zip file that contains SKILL.md.
              <% end %>
            </p>

            <.file_picker :if={@mode == "upload"} upload={@uploads.artifact} error={@file_error} />

            <.input
              :if={@mode == "external_reference"}
              field={@form[:external_url]}
              type="url"
              label="Link"
              placeholder="https://"
            />
            <.connector_fields :if={connector_form?(@kind, @form)} form={@form} />

            <fieldset id="visibility" class="mb-6">
              <legend class="mb-2 text-sm text-neutral-700 dark:text-neutral-200">
                Who can see it?
              </legend>
              <label :for={t <- @my_teams} class="mt-1 flex items-center gap-2 text-sm">
                <input
                  type="checkbox"
                  name="share_team_ids[]"
                  value={t.id}
                  id={"visibility-team-#{t.id}"}
                  checked={t.id in @share_ids}
                  class="size-4 accent-neutral-900 dark:accent-neutral-100"
                /> Everyone in {t.name}
              </label>
              <p
                :if={@my_teams == []}
                id="visibility-no-teams"
                class="mt-1 text-sm text-neutral-600 dark:text-neutral-300"
              >
                Only you will see it. You can share it once you are in a team.
              </p>
              <p
                :if={@my_teams != []}
                id="visibility-hint"
                class="mt-2 text-sm text-neutral-600 dark:text-neutral-300"
              >
                Leave every team unticked to keep it to yourself.
              </p>
            </fieldset>

            <button
              type="button"
              id="more-details-toggle"
              phx-click="toggle_details"
              aria-expanded={to_string(@details_open)}
              aria-controls="more-details"
              class="mb-4 flex cursor-pointer items-center gap-2 text-sm text-neutral-700 hover:text-neutral-900 dark:text-neutral-200 dark:hover:text-white"
            >
              <.icon
                name={if @details_open, do: "lucide-chevron-down", else: "lucide-chevron-right"}
                class="size-4"
              /> More details (optional)
            </button>

            <div id="more-details" hidden={!@details_open}>
              <.input
                :if={!guided?(@kind)}
                field={@form[:asset_type]}
                type="select"
                label="What kind of thing is it?"
                options={AssetLabels.asset_type_options()}
              />
              <.input
                :if={@mode == "snippet" and @kind != "prompt"}
                field={@form[:content_language]}
                type="select"
                label="Colour it as"
                options={AssetLabels.language_options()}
              />
              <.input
                :if={(!guided?(@kind) or @kind == "connector") and @mode != "external_reference"}
                field={@form[:external_url]}
                type="url"
                label="Link (optional)"
                placeholder="https://"
              />
              <.input
                :if={!guided?(@kind)}
                field={@form[:execution_environment]}
                type="select"
                label="Where does it run?"
                options={AssetLabels.environment_options()}
              />
              <.input
                field={@form[:platform_id]}
                value={@form.params["platform_id"]}
                type="select"
                label="Made with"
                options={PlatformComponents.options(@platforms)}
                prompt="Not sure"
              />
              <.platform_note platform={
                PlatformComponents.selected(@platforms, @form.params["platform_id"])
              } />
              <.category_and_tags_fields
                form={@form}
                categories={@categories}
                tags_text={@form.params["tags_text"] || ""}
                suggestions={@tag_suggestions}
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
            </div>

            <div class="mt-8 flex items-center gap-4">
              <.button variant="primary" phx-disable-with="Saving…">Save</.button>
              <span id="save-note" class="text-sm text-neutral-600 dark:text-neutral-300">
                {if @share_ids == [], do: "Only you will see it.", else: "Your team will see it."}
              </span>
            </div>
          </.form>
        </div>
      </.page>
    </Layouts.app>
    """
  end
end
