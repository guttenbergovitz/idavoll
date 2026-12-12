defmodule IdavollWeb.GovernanceAssetLive do
  @moduledoc "Governance metadata, history and reasoned content access for one asset (spec 0006)."
  use IdavollWeb, :live_view

  on_mount IdavollWeb.GovernanceGuard

  alias Idavoll.{Accounts, Catalogue}
  alias Idavoll.Accounts.User
  alias IdavollWeb.AssetLabels
  alias IdavollWeb.RedactionComponents, as: Redaction
  import Redaction, only: [redact_form: 1, redaction_history: 1]

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    if User.governance_admin?(socket.assigns.current_scope.user) do
      case Catalogue.get_governance_asset(socket.assigns.current_scope, id) do
        {:ok, asset} ->
          {:ok,
           socket
           |> assign(:page_title, asset.title)
           |> assign(:asset, asset)
           |> assign(:owner, Accounts.get_user(asset.owner_id))
           |> assign(:form, to_form(%{"reason" => ""}, as: :access))
           |> assign(:redact_form, Redaction.empty_form())
           |> assign(:redact_nonce, 0)
           |> load_audit_data()
           |> record_view()}

        {:error, :not_found} ->
          {:ok,
           socket
           |> put_flash(:error, "That asset does not exist.")
           |> push_navigate(to: ~p"/governance")}
      end
    else
      {:ok,
       socket
       |> put_flash(:error, "That page does not exist.")
       |> push_navigate(to: ~p"/")}
    end
  end

  @impl true
  def handle_event("open", %{"access" => params}, socket) do
    socket = load_audit_data(socket)
    reason = Map.get(params, "reason", "")

    case Catalogue.open_governance_access(
           socket.assigns.current_scope,
           socket.assigns.asset.id,
           reason
         ) do
      {:ok, _grant} ->
        {:noreply, socket |> load_audit_data() |> record_view()}

      {:error, _error} ->
        {:noreply,
         socket
         |> assign(:form, to_form(%{"reason" => reason}, as: :access))
         |> put_flash(:error, "Give a reason of at least 10 characters.")}
    end
  end

  def handle_event("redact", %{"redact" => params}, socket) do
    socket = load_audit_data(socket)
    secret = Map.get(params, "secret", "")
    reason = Map.get(params, "redaction_reason", "")

    socket =
      with %{} <- socket.assigns.content,
           {:ok, result} <-
             Catalogue.redact(
               socket.assigns.current_scope,
               socket.assigns.asset.id,
               secret,
               reason
             ) do
        socket |> load_audit_data() |> put_flash(:info, Redaction.count_message(result))
      else
        {:error, error} -> put_flash(socket, :error, Redaction.error_message(error))
        _ -> put_flash(socket, :error, "Open a content grant before redacting.")
      end

    {:noreply,
     socket
     |> assign(:redact_form, Redaction.empty_form())
     |> assign(:redact_nonce, socket.assigns.redact_nonce + 1)}
  end

  @impl true
  def handle_event("revoke", %{"id" => id}, socket) do
    case Catalogue.revoke_governance_access(socket.assigns.current_scope, id) do
      {:ok, _} ->
        {:noreply, socket |> put_flash(:info, "Access ended.") |> load_audit_data()}

      {:error, _} ->
        {:noreply,
         socket |> put_flash(:error, "That access could not be ended.") |> load_audit_data()}
    end
  end

  @impl true
  def handle_info(:governance_access_expired, socket) do
    {:noreply, load_audit_data(socket)}
  end

  defp load_audit_data(socket) do
    scope = socket.assigns.current_scope
    asset_id = socket.assigns.asset.id
    {:ok, history} = Catalogue.asset_history(scope, asset_id)
    {:ok, accesses} = Catalogue.list_governance_accesses(scope, asset_id)
    {:ok, redactions} = Catalogue.list_redactions(scope, asset_id)

    now = DateTime.utc_now()

    active_access =
      Enum.find(accesses, fn access ->
        access.admin_id == scope.user.id and is_nil(access.revocation) and
          DateTime.compare(access.expires_at, now) == :gt
      end)

    content =
      case Catalogue.governance_content(scope, asset_id) do
        {:ok, asset} when not is_nil(active_access) -> asset
        _ -> nil
      end

    previews = text_previews(content)

    history =
      Enum.map(history, fn entry ->
        Map.put(entry, :actor_name, user_name(entry.actor_id))
      end)

    accesses =
      Enum.map(accesses, fn access ->
        access
        |> Map.put(:admin_name, user_name(access.admin_id))
        |> Map.put(
          :revoked_by_name,
          access.revocation && user_name(access.revocation.revoked_by_id)
        )
        |> Map.put(
          :open?,
          is_nil(access.revocation) and DateTime.compare(access.expires_at, now) == :gt
        )
      end)

    socket
    |> assign(
      history: history,
      accesses: accesses,
      redactions: redactions,
      active_access: active_access,
      content: content,
      previews: previews
    )
    |> schedule_expiry(active_access)
  end

  # Only the current revision is previewed and downloadable for a grant (spec 0010, section 4).
  defp text_previews(%{revisions: [%{artifact: %{media_type: type}} = current | _]}) do
    case IdavollWeb.ArtifactComponents.text_preview(current.id, type) do
      nil -> %{}
      preview -> %{current.id => preview}
    end
  end

  defp text_previews(_content), do: %{}

  # Showing the content is a read: logged once per connected page view (bead idavoll-2be.26).
  defp record_view(%{assigns: %{content: %{}}} = socket) do
    if connected?(socket) do
      Catalogue.record_governance_read(
        socket.assigns.current_scope,
        socket.assigns.asset.id,
        :view
      )

      # Reload so the access log already shows this read.
      load_audit_data(socket)
    else
      socket
    end
  end

  defp record_view(socket), do: socket

  defp schedule_expiry(socket, nil), do: socket

  defp schedule_expiry(socket, active_access) do
    if connected?(socket) do
      delay = max(DateTime.diff(active_access.expires_at, DateTime.utc_now(), :millisecond), 0)
      Process.send_after(self(), :governance_access_expired, delay)
    end

    socket
  end

  defp user_name(id) when is_binary(id) do
    case Accounts.get_user(id) do
      %User{display_name: name} -> name
      _ -> "Unknown user"
    end
  end

  defp user_name(_), do: "Unknown user"

  defp changed_fields(%{changed_fields: fields}) when is_list(fields), do: fields
  defp changed_fields(_), do: []

  defp format_datetime(datetime),
    do: Calendar.strftime(datetime, "%d %b %Y, %H:%M UTC")

  defp iso_datetime(%DateTime{} = datetime), do: DateTime.to_iso8601(datetime)
  defp iso_datetime(%NaiveDateTime{} = datetime), do: NaiveDateTime.to_iso8601(datetime) <> "Z"

  defp artifact?(%{artifact: %Idavoll.Catalogue.AssetArtifact{}}), do: true
  defp artifact?(_), do: false

  defp current?(%{revisions: [current | _]}, revision), do: current.id == revision.id
  defp current?(_content, _revision), do: false

  defp binary_artifact?(%{artifact: %Idavoll.Catalogue.AssetArtifact{media_type: type}}),
    do: not Idavoll.Catalogue.ArtifactFile.text?(type)

  defp binary_artifact?(_), do: false

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:governance}>
      <.page
        id="governance-asset-page"
        back={~p"/governance"}
        back_label="Governance"
        eyebrow={"Governance · " <> AssetLabels.asset_type(@asset.asset_type)}
        title={@asset.title}
      >
        <:meta>
          <span id="governance-owner">Owner: {@owner && @owner.display_name}</span>
          <span class="text-neutral-300 dark:text-neutral-600">·</span>
          <span id="governance-platform">
            Platform: {@asset.platform.name}<span
              :if={@asset.platform.status == :prohibited}
              id="governance-flag"
              class="ml-1 text-amber-700 dark:text-amber-400"
            >(prohibited)</span>
          </span>
          <span class="text-neutral-300 dark:text-neutral-600">·</span>
          <span id="governance-visibility">{if @asset.visibility == :private,
            do: "Private",
            else: "Shared"}</span>
          <span class="text-neutral-300 dark:text-neutral-600">·</span>
          <span id="governance-lifecycle" class="capitalize">{@asset.lifecycle}</span>
          <span class="text-neutral-300 dark:text-neutral-600">·</span>
          <span id="governance-created">Created {Calendar.strftime(@asset.inserted_at, "%d %b %Y")}</span>
        </:meta>

        <div class="grid gap-12 lg:grid-cols-[minmax(0,1fr)_20rem]">
          <div class="min-w-0 space-y-12">
            <section id="governance-history" aria-labelledby="governance-history-title">
              <div class="mb-5 flex items-center gap-2">
                <.icon name="lucide-shield-check" class="size-4 text-neutral-500" />
                <h2
                  id="governance-history-title"
                  class="text-2xs uppercase tracking-[0.25em] text-neutral-500"
                >
                  Asset history
                </h2>
              </div>
              <p :if={@history == []} class="py-4 text-sm font-light text-neutral-500">
                No history recorded.
              </p>
              <ol
                :if={@history != []}
                class="divide-y divide-neutral-200 border-y border-neutral-200 dark:divide-neutral-800 dark:border-neutral-800"
              >
                <li
                  :for={{entry, index} <- Enum.with_index(@history)}
                  id={"governance-history-#{index}"}
                  class="py-4"
                >
                  <div class="flex flex-wrap items-baseline justify-between gap-2">
                    <p class="text-sm">{entry.action}</p>
                    <time datetime={iso_datetime(entry.at)} class="text-2xs text-neutral-500">
                      {format_datetime(entry.at)}
                    </time>
                  </div>
                  <p class="mt-1 text-xs font-light text-neutral-500">
                    {entry.actor_name} · {entry.channel || "Unknown channel"}
                  </p>
                  <p
                    :for={note <- entry.notes}
                    class="mt-2 text-xs text-amber-700 dark:text-amber-400"
                  >
                    {note}
                  </p>
                  <ul :if={changed_fields(entry) != []} class="mt-2 flex flex-wrap gap-2">
                    <li
                      :for={field <- changed_fields(entry)}
                      class="border border-neutral-200 px-2 py-1 text-2xs text-neutral-500 dark:border-neutral-800"
                    >
                      {field}
                    </li>
                  </ul>
                </li>
              </ol>
            </section>

            <%= if @content do %>
              <section
                id="governance-content"
                aria-labelledby="governance-content-title"
                class="border border-neutral-200 p-6 dark:border-neutral-800"
              >
                <div class="mb-5 flex flex-wrap items-start justify-between gap-4">
                  <div>
                    <h2
                      id="governance-content-title"
                      class="flex items-center gap-2 text-2xs uppercase tracking-[0.25em] text-neutral-500"
                    >
                      <.icon name="lucide-lock" class="size-4" /> Asset content
                    </h2>
                    <p class="mt-2 text-xs font-light text-neutral-500">
                      Access is logged and expires at <time datetime={
                        DateTime.to_iso8601(@active_access.expires_at)
                      }>{format_datetime(@active_access.expires_at)}</time>.
                    </p>
                  </div>
                  <button
                    id="governance-end-access"
                    type="button"
                    phx-click="revoke"
                    phx-value-id={@active_access.id}
                    class="cursor-pointer border border-neutral-900 px-3 py-1.5 text-2xs uppercase tracking-widest transition-colors hover:bg-neutral-900 hover:text-white dark:border-neutral-100 dark:hover:bg-neutral-100 dark:hover:text-neutral-900"
                  >
                    End access now
                  </button>
                </div>

                <div class="space-y-8">
                  <section>
                    <h3 class="mb-2 text-2xs uppercase tracking-widest text-neutral-500">Summary</h3>
                    <p class="text-sm font-light leading-relaxed">{@content.summary}</p>
                  </section>

                  <section :if={@content.usage_notes}>
                    <h3 class="mb-2 text-2xs uppercase tracking-widest text-neutral-500">
                      Usage notes
                    </h3>
                    <p class="whitespace-pre-wrap text-sm font-light leading-relaxed">
                      {@content.usage_notes}
                    </p>
                  </section>

                  <section :if={@content.external_url}>
                    <h3 class="mb-2 text-2xs uppercase tracking-widest text-neutral-500">
                      External URL
                    </h3>
                    <p class="break-all text-sm font-light">{@content.external_url}</p>
                  </section>

                  <section :if={@content.execution_notes}>
                    <h3 class="mb-2 text-2xs uppercase tracking-widest text-neutral-500">
                      Execution notes
                    </h3>
                    <p class="whitespace-pre-wrap text-sm font-light leading-relaxed">
                      {@content.execution_notes}
                    </p>
                  </section>

                  <section :if={@content.access_methods != []}>
                    <h3 class="mb-3 text-2xs uppercase tracking-widest text-neutral-500">
                      Access methods
                    </h3>
                    <ul class="space-y-3">
                      <li
                        :for={method <- @content.access_methods}
                        class="border-l border-neutral-300 pl-4 dark:border-neutral-700"
                      >
                        <p class="text-sm">{method.label || "Access method"}</p>
                        <p :if={method.url} class="mt-1 break-all text-xs font-light text-neutral-500">
                          {method.url}
                        </p>
                        <p
                          :if={method.instructions}
                          class="mt-1 whitespace-pre-wrap text-xs font-light text-neutral-500"
                        >
                          {method.instructions}
                        </p>
                      </li>
                    </ul>
                  </section>

                  <section :if={@content.prerequisites != []}>
                    <h3 class="mb-3 text-2xs uppercase tracking-widest text-neutral-500">
                      Prerequisites
                    </h3>
                    <ul class="list-disc space-y-2 pl-5 text-sm font-light">
                      <li :for={prerequisite <- @content.prerequisites}>
                        {prerequisite.description}
                      </li>
                    </ul>
                  </section>

                  <section :if={@content.revisions != []}>
                    <h3 class="mb-3 text-2xs uppercase tracking-widest text-neutral-500">
                      Revisions
                    </h3>
                    <ol class="space-y-5">
                      <li
                        :for={revision <- @content.revisions}
                        class="border-t border-neutral-200 pt-4 dark:border-neutral-800"
                      >
                        <p class="mb-2 text-2xs uppercase tracking-widest text-neutral-500">
                          Revision {revision.number} · {format_datetime(revision.inserted_at)}
                        </p>
                        <p
                          :if={artifact?(revision)}
                          id={"governance-artifact-#{revision.number}"}
                          class="text-sm font-light"
                        >
                          <.icon name="lucide-file" class="size-4" />
                          <span id="governance-artifact-name">{revision.artifact.filename}</span>
                          <span class="text-neutral-500">
                            · {revision.artifact.media_type} · {revision.artifact.size_bytes} bytes
                          </span>
                        </p>
                        <div :if={artifact?(revision) && current?(@content, revision)} class="mt-3">
                          <a
                            id={"governance-download-#{revision.number}"}
                            href={~p"/assets/#{@asset.id}/revisions/#{revision.id}/download"}
                            download
                            class="inline-flex items-center gap-2 border border-neutral-900 px-3 py-1.5 text-2xs uppercase tracking-widest transition-colors hover:bg-neutral-900 hover:text-white dark:border-neutral-100 dark:hover:bg-neutral-100 dark:hover:text-neutral-900"
                          >
                            <.icon name="lucide-download" class="size-3.5" /> Download
                          </a>
                          <pre
                            :if={@previews[revision.id]}
                            id="governance-artifact-preview"
                            class="mt-3 max-h-[32rem] overflow-auto border border-neutral-200 bg-neutral-50 p-4 font-mono text-xs leading-relaxed whitespace-pre dark:border-neutral-800 dark:bg-neutral-950"
                          >{@previews[revision.id].text}</pre>
                          <p
                            :if={@previews[revision.id] && @previews[revision.id].truncated?}
                            class="mt-2 text-2xs font-light text-neutral-500"
                          >
                            Preview cut at 200 KB. Download the file to read all of it.
                          </p>
                        </div>
                        <pre
                          :if={!artifact?(revision)}
                          class="overflow-x-auto whitespace-pre-wrap break-words rounded-none bg-neutral-50 p-4 text-xs leading-relaxed dark:bg-neutral-900"
                        >{revision.content}</pre>
                      </li>
                    </ol>
                  </section>
                </div>

                <div
                  id="governance-redaction"
                  class="mt-10 border-t border-neutral-200 pt-6 dark:border-neutral-800"
                >
                  <p
                    :if={Enum.any?(@content.revisions, &binary_artifact?/1)}
                    id="governance-redaction-binary-note"
                    class="mb-4 max-w-xl text-xs font-light text-neutral-500"
                  >
                    PDF and zip files cannot be redacted. Only text is rewritten.
                  </p>
                  <h3 class="mb-4 flex items-center gap-2 text-2xs uppercase tracking-widest text-neutral-500">
                    <.icon name="lucide-eraser" class="size-4" /> Redact a secret
                  </h3>
                  <.redact_form
                    id="governance-redact-form"
                    form={@redact_form}
                    nonce={@redact_nonce}
                    reason_required
                  />
                </div>
              </section>
            <% else %>
              <section class="border border-neutral-200 p-6 dark:border-neutral-800">
                <div class="mb-5 flex items-center gap-2">
                  <.icon name="lucide-lock" class="size-4 text-neutral-500" />
                  <h2 class="text-2xs uppercase tracking-[0.25em] text-neutral-500">
                    Private content
                  </h2>
                </div>
                <p class="mb-6 max-w-xl text-sm font-light leading-relaxed text-neutral-500">
                  Open a time-limited, audited grant with a reason to view this asset's content.
                </p>
                <.form for={@form} id="governance-open-form" phx-submit="open" class="max-w-xl">
                  <.input
                    field={@form[:reason]}
                    id="governance-open-reason"
                    type="textarea"
                    rows="3"
                    label="Reason for access"
                    placeholder="e.g. Security review ticket 123"
                    required
                  />
                  <div class="mt-5 flex flex-wrap items-center gap-3">
                    <.button id="governance-open-button" variant="primary">
                      Open content for 15 minutes
                    </.button>
                    <span class="text-2xs font-light text-neutral-500">The reason is retained in the access log.</span>
                  </div>
                </.form>
              </section>
            <% end %>
          </div>

          <aside
            id="governance-accesses"
            class="h-fit border-t border-neutral-200 pt-6 lg:border-l lg:border-t-0 lg:pl-6 lg:pt-0 dark:border-neutral-800"
          >
            <h2 class="mb-4 flex items-center gap-2 text-2xs uppercase tracking-[0.25em] text-neutral-500">
              <.icon name="lucide-eraser" class="size-4" /> Redactions
            </h2>
            <.redaction_history id="governance-redactions" redactions={@redactions} />
            <h2 class="mt-10 mb-4 flex items-center gap-2 text-2xs uppercase tracking-[0.25em] text-neutral-500">
              <.icon name="lucide-lock" class="size-4" /> Content access log
            </h2>
            <p :if={@accesses == []} class="text-sm font-light text-neutral-500">
              No content access grants recorded.
            </p>
            <ol :if={@accesses != []} class="space-y-4">
              <li
                :for={access <- @accesses}
                id={"governance-access-#{access.id}"}
                class="border-b border-neutral-200 pb-4 dark:border-neutral-800"
              >
                <p class="text-sm">{access.admin_name}</p>
                <p class="mt-1 text-xs font-light text-neutral-600 dark:text-neutral-400">
                  {access.reason}
                </p>
                <p class="mt-2 text-2xs text-neutral-500">
                  Opened {format_datetime(access.inserted_at)} · expires {format_datetime(
                    access.expires_at
                  )}
                </p>
                <p
                  :if={access.revocation}
                  id={"governance-access-#{access.id}-revoked"}
                  class="mt-1 text-2xs text-neutral-500"
                >
                  Ended early {format_datetime(access.revocation.inserted_at)} by {access.revoked_by_name}
                </p>
                <p id={"governance-access-#{access.id}-reads"} class="mt-1 text-2xs text-neutral-500">
                  <%= if access.reads == [] do %>
                    Content not read
                  <% else %>
                    Read {length(access.reads)} {if length(access.reads) == 1,
                      do: "time",
                      else: "times"}: {Enum.map_join(
                      access.reads,
                      ", ",
                      &"#{&1.kind} #{format_datetime(&1.inserted_at)}"
                    )}
                  <% end %>
                </p>
                <button
                  :if={access.open? and access.admin_id != @current_scope.user.id}
                  id={"governance-revoke-#{access.id}"}
                  type="button"
                  phx-click="revoke"
                  phx-value-id={access.id}
                  data-confirm="End this colleague's access now?"
                  class="mt-2 cursor-pointer text-2xs uppercase tracking-widest text-red-600 underline underline-offset-2"
                >
                  End this access
                </button>
              </li>
            </ol>
          </aside>
        </div>
      </.page>
    </Layouts.app>
    """
  end
end
