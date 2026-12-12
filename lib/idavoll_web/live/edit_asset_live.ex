defmodule IdavollWeb.EditAssetLive do
  @moduledoc """
  The owner edits an asset (spec 0002). Details and pasted content are separate actions, so a
  content change always becomes a new revision and never rewrites an old one.
  """
  use IdavollWeb, :live_view

  alias Idavoll.Catalogue
  alias IdavollWeb.{AssetFieldRules, AssetLabels, AssetParams}
  alias IdavollWeb.SecretWarningComponents, as: SecretWarning
  import SecretWarning, only: [secret_warning: 1]
  import IdavollWeb.ArtifactComponents, only: [allow_artifact: 1, file_picker: 1]
  alias IdavollWeb.ArtifactComponents
  alias IdavollWeb.PlatformComponents
  import PlatformComponents, only: [platform_warning: 1, platform_note: 1]
  import IdavollWeb.ConnectorComponents, only: [connector_fields: 1, connector_form?: 2]
  import IdavollWeb.TagComponents, only: [category_and_tags_fields: 1]

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    scope = socket.assigns.current_scope

    with {:ok, asset} <- Catalogue.get_asset(scope, id),
         true <- Catalogue.owner?(scope, asset),
         true <- asset.lifecycle != :retired do
      {:ok,
       socket
       |> assign(:page_title, "Edit #{asset.title}")
       |> allow_artifact()
       |> assign_asset(asset)}
    else
      _ ->
        {:ok,
         socket
         |> put_flash(:error, "Only the owner can edit an asset that is not retired.")
         |> push_navigate(to: ~p"/my-apps")}
    end
  end

  defp assign_asset(socket, asset) do
    current = List.first(asset.revisions)
    form = Catalogue.update_form(socket.assigns.current_scope, asset)

    socket
    |> assign(:asset, asset)
    |> assign(:form, to_form(form))
    |> assign(:prerequisites_text, AssetParams.prerequisites_text(asset.prerequisites))
    |> assign(:tags_text, AssetParams.tags_text(asset.tags))
    |> assign(:content_form, to_form(%{"content" => current && current.content}, as: :revision))
    |> assign(:content_error, nil)
    # Every asset has a category and a platform, so the details are open from the start.
    |> assign(:details_open, true)
    |> assign(:file_error, nil)
    |> assign(:secret_hits, {nil, []})
    |> assign(:platform_risk, nil)
    |> assign(:confirmed, %{})
    |> assign(:platforms, platforms(socket))
    |> assign(:categories, categories(socket))
    |> assign(:tag_suggestions, Catalogue.known_tags(socket.assigns.current_scope))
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

  @impl true
  def handle_event("toggle_details", _params, socket),
    do: {:noreply, update(socket, :details_open, &(!&1))}

  def handle_event("validate", %{"asset" => params}, socket) do
    form = AshPhoenix.Form.validate(socket.assigns.form.source, details(params, socket))

    {:noreply,
     socket
     |> assign(:form, to_form(form))
     |> assign(:secret_hits, {nil, []})
     |> assign(:platform_risk, nil)
     |> assign(:confirmed, %{})
     |> assign(:prerequisites_text, params["prerequisites_text"])
     |> assign(:tags_text, params["tags_text"] || socket.assigns.tags_text)}
  end

  def handle_event("save", %{"asset" => params}, socket) do
    confirmed = AssetParams.confirmations(socket.assigns.confirmed, params)

    case Catalogue.update_asset(
           socket.assigns.current_scope,
           socket.assigns.asset,
           Map.merge(details(params, socket), confirmed)
         ) do
      {:ok, asset} ->
        {:noreply,
         socket |> put_flash(:info, "Saved.") |> push_navigate(to: ~p"/assets/#{asset.id}")}

      {:error, error} ->
        form =
          AshPhoenix.Form.validate(socket.assigns.form.source, details(params, socket),
            errors: true
          )

        {:noreply,
         socket
         |> assign(:confirmed, confirmed)
         |> assign(:secret_hits, {:details, SecretWarning.hits(error)})
         |> assign(:platform_risk, PlatformComponents.risk(error))
         |> assign(:form, to_form(form))}
    end
  end

  def handle_event("save_content", %{"revision" => %{"content" => content} = params}, socket) do
    scope = socket.assigns.current_scope
    confirm? = params["confirm_secret_risk"] == "true"

    case Catalogue.replace_content(scope, socket.assigns.asset, content,
           confirm_secret_risk: confirm?
         ) do
      {:ok, asset} ->
        {:noreply,
         socket
         |> put_flash(:info, "Saved as a new revision.")
         |> push_navigate(to: ~p"/assets/#{asset.id}")}

      {:error, error} ->
        {:noreply,
         socket
         |> assign(:content_form, to_form(%{"content" => content}, as: :revision))
         |> assign(:secret_hits, {:content, SecretWarning.hits(error)})
         |> assign(:content_error, content_error(error))}
    end
  end

  def handle_event("validate_file", _params, socket),
    do: {:noreply, assign(socket, :file_error, nil)}

  def handle_event("save_file", params, socket) do
    case ArtifactComponents.read_file(socket) do
      nil ->
        {:noreply, assign(socket, :file_error, "Please choose a file to upload.")}

      file ->
        confirm? = get_in(params, ["revision", "confirm_secret_risk"]) == "true"

        case Catalogue.replace_content(socket.assigns.current_scope, socket.assigns.asset, nil,
               file: file,
               confirm_secret_risk: confirm?
             ) do
          {:ok, asset} ->
            {:noreply,
             socket
             |> put_flash(:info, "Saved as a new revision.")
             |> push_navigate(to: ~p"/assets/#{asset.id}")}

          {:error, error} ->
            {:noreply,
             socket
             |> assign(:secret_hits, {:content, SecretWarning.hits(error)})
             |> assign(:file_error, ArtifactComponents.file_error(error))}
        end
    end
  end

  def handle_event("dismiss_secret_warning", _params, socket),
    do: {:noreply, assign(socket, :secret_hits, {nil, []})}

  def handle_event("dismiss_platform_warning", _params, socket),
    do: {:noreply, assign(socket, :platform_risk, nil)}

  def handle_event("retire", _params, socket) do
    case Catalogue.retire_asset(socket.assigns.current_scope, socket.assigns.asset) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, "Retired. It stays in My things and keeps its history.")
         |> push_navigate(to: ~p"/my-apps")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "That asset cannot be retired.")}
    end
  end

  defp details(params, socket), do: AssetParams.details(params, socket.assigns.asset.source_kind)

  defp warning_hits({form, hits}, form), do: hits
  defp warning_hits(_, _), do: []

  defp content_error(%Ash.Error.Invalid{} = error) do
    cond do
      SecretWarning.hits(error) != [] -> nil
      Exception.message(error) =~ "length" -> "Must be at most 64 KiB."
      true -> "Paste the new content."
    end
  end

  defp content_error(_), do: "That change could not be saved."

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:my_apps}>
      <.page
        eyebrow="Edit"
        title={@asset.title}
        back={~p"/assets/#{@asset.id}"}
        back_label="Back to the asset"
        width={:prose}
      >
        <.form for={@form} id="edit-asset-form" phx-change="validate" phx-submit="save">
          <.secret_warning
            hits={warning_hits(@secret_hits, :details)}
            name="asset[confirm_secret_risk]"
          />
          <.platform_warning risk={@platform_risk} name="asset[confirm_platform_risk]" />
          <.input field={@form[:title]} label="Name" phx-debounce="400" />
          <.input field={@form[:summary]} type="textarea" rows="2" label="What does it do?" />
          <.connector_fields :if={connector_form?(nil, @form)} form={@form} />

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
            /> More details
          </button>

          <div id="more-details" hidden={!@details_open}>
            <.input
              field={@form[:asset_type]}
              type="select"
              label="What kind of thing is it?"
              options={AssetLabels.asset_type_options()}
            />
            <div :if={AssetFieldRules.language?(@form[:asset_type].value, @asset)}>
              <.input
                field={@form[:content_language]}
                type="select"
                label="Colour it as"
                options={AssetLabels.language_options()}
              />
            </div>
            <.input
              :if={AssetFieldRules.link?(@form[:asset_type].value, @asset, @form.params)}
              field={@form[:external_url]}
              type="url"
              label={if @asset.source_kind == :external_url, do: "Link", else: "Link (optional)"}
              placeholder="https://"
            />
            <.input
              :if={AssetFieldRules.environment?(@form[:asset_type].value)}
              field={@form[:execution_environment]}
              type="select"
              label="Where does it run?"
              options={AssetLabels.environment_options()}
            />
            <.input
              field={@form[:platform_id]}
              type="select"
              label="Made with"
              options={PlatformComponents.options(@platforms, @asset.platform_id)}
            />
            <.platform_note platform={
              PlatformComponents.selected(
                @platforms,
                @form.params["platform_id"] || @asset.platform_id
              )
            } />
            <.category_and_tags_fields
              form={@form}
              categories={@categories}
              current_category_id={@asset.category_id}
              tags_text={@tags_text}
              suggestions={@tag_suggestions}
              id_prefix="edit"
            />
            <.input
              field={@form[:usage_notes]}
              type="textarea"
              rows="3"
              label="How do people use it?"
            />
            <.input
              name="asset[prerequisites_text]"
              id="edit_prerequisites_text"
              type="textarea"
              rows="2"
              label="What do they need first? (one per line)"
              value={@prerequisites_text}
            />
          </div>

          <.button variant="primary" phx-disable-with="Saving…">Save details</.button>
        </.form>

        <.form
          :if={@asset.source_kind == :inline_text}
          for={@content_form}
          id="edit-content-form"
          phx-submit="save_content"
          class="mt-16 border-t border-neutral-200 pt-12 dark:border-neutral-800"
        >
          <.secret_warning
            hits={warning_hits(@secret_hits, :content)}
            name="revision[confirm_secret_risk]"
          />
          <h2 class="mb-2 text-xl font-thin tracking-tight">Content</h2>
          <p class="mb-6 text-sm font-light text-neutral-500">
            Saving creates revision {length(@asset.revisions) + 1}. Earlier revisions stay as they are.
          </p>
          <.input
            field={@content_form[:content]}
            type="textarea"
            rows="12"
            label="The text or code"
            class="w-full border border-neutral-300 bg-white px-3 py-2 font-mono text-xs dark:border-neutral-700 dark:bg-neutral-900"
            errors={List.wrap(@content_error)}
          />
          <.button phx-disable-with="Saving…">Save as new revision</.button>
        </.form>

        <form
          :if={@asset.source_kind == :stored_artifact}
          id="edit-file-form"
          phx-change="validate_file"
          phx-submit="save_file"
          class="mt-16 border-t border-neutral-200 pt-12 dark:border-neutral-800"
        >
          <.secret_warning
            hits={warning_hits(@secret_hits, :content)}
            name="revision[confirm_secret_risk]"
          />
          <h2 class="mb-2 text-xl font-thin tracking-tight">File</h2>
          <p class="mb-6 text-sm font-light text-neutral-500">
            Saving creates revision {length(@asset.revisions) + 1}. Earlier revisions stay as they are.
          </p>
          <.file_picker id="artifact" upload={@uploads.artifact} error={@file_error} />
          <.button phx-disable-with="Saving…">Save as new revision</.button>
        </form>

        <div class="mt-16 border-t border-neutral-200 pt-12 dark:border-neutral-800">
          <h2 class="mb-2 text-xl font-thin tracking-tight">Retire</h2>
          <p class="mb-6 text-sm font-light text-neutral-500">
            Retired assets disappear from discovery but stay in My things and keep their history. This cannot be undone yet.
          </p>
          <button
            id="retire-asset"
            type="button"
            phx-click="retire"
            data-confirm="Retire this asset? Colleagues will no longer find it."
            class="inline-flex cursor-pointer items-center gap-2 border border-red-600 px-5 py-2.5 text-xs uppercase tracking-wide text-red-600 transition-colors hover:bg-red-600 hover:text-white"
          >
            <.icon name="lucide-archive" class="size-4" /> Retire
          </button>
        </div>
      </.page>
    </Layouts.app>
    """
  end
end
