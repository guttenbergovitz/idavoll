defmodule IdavollWeb.AssetLive do
  @moduledoc """
  An asset and how to use it. Everything the owner wrote is rendered as escaped text; snippets
  are never executed or rendered as HTML (I12, threat model T12 to T14).
  """
  use IdavollWeb, :live_view

  alias Idavoll.{Accounts, Catalogue}
  alias IdavollWeb.ArtifactComponents
  alias IdavollWeb.AssetLabels
  alias IdavollWeb.CodeComponents
  import IdavollWeb.ConnectorComponents, only: [connector_panel: 1]
  import IdavollWeb.TagComponents, only: [tag_links: 1]
  alias Idavoll.Catalogue.UseGuide
  alias Idavoll.Usage
  alias IdavollWeb.RedactionComponents, as: Redaction
  import Redaction, only: [redact_form: 1, redaction_history: 1]

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    case Catalogue.get_asset(socket.assigns.current_scope, id) do
      {:ok, asset} ->
        # Mount runs once without and once with a connection; only the real visit is counted.
        if connected?(socket), do: Usage.record(socket.assigns.current_scope, asset, :view)

        {:ok,
         socket
         |> assign(:page_title, asset.title)
         |> assign(:asset, asset)
         |> assign(:owner, Accounts.get_user(asset.owner_id))
         |> assign(:owner?, Catalogue.owner?(socket.assigns.current_scope, asset))
         |> assign_usage()
         |> assign_revision(List.first(asset.revisions))
         |> assign(:redact_form, Redaction.empty_form())
         |> assign(:redact_nonce, 0)
         |> assign(:leak_open, false)
         |> assign_teams()
         |> assign_redactions()}

      {:error, :not_found} ->
        {:ok,
         socket
         |> put_flash(:error, "That asset does not exist or is not shared with you.")
         |> push_navigate(to: ~p"/")}
    end
  end

  # Only the owner sees how often the asset is taken (spec 0013). Counts, never people.
  defp assign_usage(%{assigns: %{owner?: true, asset: asset}} = socket),
    do: assign(socket, :usage, Usage.totals([asset.id])[asset.id])

  defp assign_usage(socket), do: assign(socket, :usage, nil)

  defp assign_revision(socket, revision) do
    artifact = artifact(revision)

    socket
    |> assign(:revision, revision)
    |> assign(:artifact, artifact)
    |> assign(:preview, preview(revision, artifact))
    |> assign(:skill, skill(socket.assigns.asset, revision))
    |> assign(:guide, UseGuide.build(socket.assigns.asset))
  end

  # A skill zip is read in memory for its name, description, file list and SKILL.md (spec 0011).
  defp skill(asset, revision) do
    case Catalogue.skill_info(asset, revision) do
      {:ok, info} -> info
      :error -> nil
    end
  end

  defp artifact(%{artifact: %Idavoll.Catalogue.AssetArtifact{} = artifact}), do: artifact
  defp artifact(_), do: nil

  # The asset was authorised by get_asset; the text is shown escaped and cut at 200 KB.
  defp preview(revision, %{media_type: media_type}),
    do: ArtifactComponents.text_preview(revision.id, media_type)

  defp preview(_revision, _artifact), do: nil

  defp connector?(asset),
    do: asset.asset_type == :mcp_server or not is_nil(asset.endpoint_url)

  defp human_size(bytes) when bytes < 1024, do: "#{bytes} B"
  defp human_size(bytes) when bytes < 1_048_576, do: "#{Float.round(bytes / 1024, 1)} KB"
  defp human_size(bytes), do: "#{Float.round(bytes / 1_048_576, 1)} MB"

  # Teams the owner can share with, and which of them have it now.
  # Also the assistant requests waiting for the owner (spec 0005, section 3).
  defp assign_teams(%{assigns: %{owner?: true}} = socket) do
    scope = socket.assigns.current_scope
    {:ok, teams} = Accounts.list_my_teams(scope)
    {:ok, pending} = Catalogue.list_pending(scope, socket.assigns.asset)

    assign(socket,
      my_teams: teams,
      shared_ids: Catalogue.shared_team_ids(socket.assigns.asset),
      pending: pending,
      stale_ids: for(p <- pending, Catalogue.stale_request?(p, socket.assigns.asset), do: p.id)
    )
  end

  defp assign_teams(socket),
    do: assign(socket, my_teams: [], shared_ids: [], pending: [], stale_ids: [])

  defp assign_redactions(%{assigns: %{owner?: true}} = socket) do
    {:ok, redactions} =
      Catalogue.list_redactions(socket.assigns.current_scope, socket.assigns.asset)

    assign(socket, :redactions, redactions)
  end

  defp assign_redactions(socket), do: assign(socket, :redactions, [])

  defp describe(%{action: :retire}, _teams), do: "Retire this asset"
  defp describe(%{params: %{"team_ids" => []}}, _teams), do: "Make this asset private"

  defp describe(%{params: %{"team_ids" => ids}}, teams) do
    names = for t <- teams, t.id in ids, do: t.name
    unknown = length(ids) - length(names)
    names = if unknown > 0, do: names ++ ["#{unknown} team(s) you are not in"], else: names
    "Share with " <> Enum.join(names, ", ")
  end

  defp reload(socket) do
    case Catalogue.get_asset(socket.assigns.current_scope, socket.assigns.asset.id) do
      {:ok, asset} ->
        socket |> assign(:asset, asset) |> assign_revision(List.first(asset.revisions))

      {:error, :not_found} ->
        socket
    end
    |> assign_teams()
    |> assign_redactions()
  end

  # Counted only for the person who is not the owner. The link itself is followed by the browser.
  @impl true
  def handle_event("opened", _params, socket) do
    Usage.record(socket.assigns.current_scope, socket.assigns.asset, :open)
    {:noreply, socket}
  end

  def handle_event("copied", _params, socket) do
    Usage.record(socket.assigns.current_scope, socket.assigns.asset, :copy)
    {:noreply, socket}
  end

  def handle_event("redact", %{"redact" => params}, %{assigns: %{owner?: true}} = socket) do
    secret = Map.get(params, "secret", "")
    reason = params |> Map.get("redaction_reason", "") |> blank_to_nil()

    socket =
      case Catalogue.redact(socket.assigns.current_scope, socket.assigns.asset.id, secret, reason) do
        {:ok, result} ->
          socket |> reload() |> put_flash(:info, Redaction.count_message(result))

        {:error, error} ->
          put_flash(socket, :error, Redaction.error_message(error))
      end

    {:noreply, socket |> reset_redact_form() |> assign(:leak_open, true)}
  end

  def handle_event("toggle_leak", _params, socket),
    do: {:noreply, update(socket, :leak_open, &(!&1))}

  def handle_event("share", params, socket) do
    scope = socket.assigns.current_scope
    team_ids = params |> Map.get("team_ids", []) |> List.wrap()

    result =
      if team_ids == [],
        do: Catalogue.make_private(scope, socket.assigns.asset),
        else: Catalogue.share(scope, socket.assigns.asset, team_ids)

    case result do
      {:ok, _} ->
        {:ok, asset} = Catalogue.get_asset(scope, socket.assigns.asset.id)

        message =
          if team_ids == [],
            do: "Now private.",
            else: "Shared. Team members can find it in Discover."

        {:noreply, socket |> assign(:asset, asset) |> assign_teams() |> put_flash(:info, message)}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "That could not be shared.")}
    end
  end

  def handle_event("confirm_pending", %{"id" => id}, socket) do
    case Catalogue.confirm_pending(socket.assigns.current_scope, id) do
      {:ok, _} ->
        {:noreply, socket |> reload() |> put_flash(:info, "Done. The request was confirmed.")}

      {:error, :content_changed} ->
        {:noreply,
         socket
         |> reload()
         |> put_flash(
           :error,
           "This asset changed after it was requested, so nothing was shared. Decline the request and ask again."
         )}

      {:error, _} ->
        {:noreply, socket |> reload() |> put_flash(:error, "That request is no longer open.")}
    end
  end

  def handle_event("decline_pending", %{"id" => id}, socket) do
    case Catalogue.decline_pending(socket.assigns.current_scope, id) do
      {:ok, _} ->
        {:noreply, socket |> reload() |> put_flash(:info, "Declined. Nothing changed.")}

      {:error, _} ->
        {:noreply, socket |> reload() |> put_flash(:error, "That request is no longer open.")}
    end
  end

  defp reset_redact_form(socket) do
    socket
    |> assign(:redact_form, Redaction.empty_form())
    |> assign(:redact_nonce, socket.assigns.redact_nonce + 1)
  end

  defp blank_to_nil(value) when is_binary(value) do
    if String.trim(value) == "", do: nil, else: value
  end

  defp blank_to_nil(_), do: nil

  defp visibility_label(:private, true), do: "Private: only you can see it"
  defp visibility_label(:private, false), do: "Private"
  defp visibility_label(_shared, _owner?), do: "Shared with teams"

  @impl true
  # Owners can open earlier revisions (spec 0002). Others always see the current one.
  def handle_params(
        %{"revision" => number},
        _uri,
        %{assigns: %{asset: asset, owner?: true}} = socket
      ) do
    revision =
      Enum.find(asset.revisions, &(to_string(&1.number) == number)) || List.first(asset.revisions)

    {:noreply, assign_revision(socket, revision)}
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.page
        id="asset"
        eyebrow={AssetLabels.asset_type(@asset.asset_type)}
        title={@asset.title}
        title_id="asset-title"
        lede={@asset.summary}
        lede_id="asset-summary"
        back={if @owner?, do: ~p"/my-apps", else: ~p"/discover"}
        back_label={if @owner?, do: "My things", else: "Find"}
      >
        <:meta>
          <span id="asset-owner">Owner: {@owner && @owner.display_name}</span>
          <span class="text-neutral-300 dark:text-neutral-600">·</span>
          <span id="asset-visibility">{visibility_label(@asset.visibility, @owner?)}</span>
          <span class="text-neutral-300 dark:text-neutral-600">·</span>
          <span id="asset-lifecycle" class="capitalize">{@asset.lifecycle}</span>
          <span
            id="asset-not-reviewed"
            class="border border-dashed border-neutral-300 px-2 py-0.5 text-2xs uppercase tracking-widest dark:border-neutral-700"
          >
            Not reviewed
          </span>
          <span id="asset-not-reviewed-note" class="text-neutral-500">nobody has checked it yet</span>
          <.tag_links tags={@asset.tags} id="asset-tags" />
        </:meta>
        <:actions>
          <.button
            :if={@owner? and @asset.lifecycle != :retired}
            id="edit-asset"
            navigate={~p"/assets/#{@asset.id}/edit"}
          >
            <.icon name="lucide-pencil" class="size-4" /> Edit
          </.button>
        </:actions>

        <section
          :if={@pending != []}
          id="pending-actions"
          class="mb-12 border border-amber-500/60 bg-amber-50 p-5 dark:bg-amber-950/30"
        >
          <h2 class="mb-1 flex items-center gap-2 text-2xs uppercase tracking-[0.25em] text-amber-800 dark:text-amber-300">
            <.icon name="lucide-bot" class="size-3.5" /> Your assistant is asking
          </h2>
          <p class="mb-4 text-xs font-light text-neutral-600 dark:text-neutral-400">
            Nothing changes until you confirm. Requests expire after 24 hours.
          </p>
          <ul class="space-y-3">
            <li
              :for={p <- @pending}
              id={"pending-#{p.id}"}
              class="flex flex-wrap items-center justify-between gap-3"
            >
              <span class="text-sm font-light">
                {describe(p, @my_teams)}
                <span class="ml-2 text-2xs text-neutral-500">
                  asked {Calendar.strftime(p.inserted_at, "%d %b %Y, %H:%M")} UTC
                </span>
                <span
                  :if={p.id in @stale_ids}
                  id={"stale-#{p.id}"}
                  class="mt-1 block text-xs text-red-700 dark:text-red-400"
                >
                  This asset changed after it was requested{if p.revision_number,
                    do: " (it was revision #{p.revision_number})"}. Decline this request and ask again, so you confirm what you see now.
                </span>
              </span>
              <span class="flex gap-2">
                <button
                  :if={p.id not in @stale_ids}
                  id={"confirm-#{p.id}"}
                  type="button"
                  phx-click="confirm_pending"
                  phx-value-id={p.id}
                  class="cursor-pointer border border-neutral-900 bg-neutral-900 px-3 py-1.5 text-2xs uppercase tracking-widest text-white transition-colors hover:bg-neutral-700 dark:border-neutral-100 dark:bg-neutral-100 dark:text-neutral-900 dark:hover:bg-neutral-300"
                >
                  Confirm
                </button>
                <button
                  id={"decline-#{p.id}"}
                  type="button"
                  phx-click="decline_pending"
                  phx-value-id={p.id}
                  class="cursor-pointer border border-neutral-900 px-3 py-1.5 text-2xs uppercase tracking-widest transition-colors hover:bg-neutral-900 hover:text-white dark:border-neutral-100 dark:hover:bg-neutral-100 dark:hover:text-neutral-900"
                >
                  Decline
                </button>
              </span>
            </li>
          </ul>
        </section>

        <section class="grid grid-cols-1 gap-10 md:grid-cols-[1fr_16rem]">
          <div class="min-w-0 space-y-10">
            <section :if={@asset.prerequisites != []} id="asset-prerequisites">
              <h2 class="mb-3 text-2xs uppercase tracking-[0.25em] text-neutral-500">
                You will need
              </h2>
              <ul class="space-y-1 text-sm leading-relaxed">
                <li :for={p <- @asset.prerequisites} class="flex gap-2">
                  <.icon name="lucide-check" class="mt-0.5 size-4 shrink-0 text-neutral-500" />
                  {p.description}
                </li>
              </ul>
            </section>

            <section id="how-to-use" aria-labelledby="how-to-use-title">
              <h2
                id="how-to-use-title"
                class="mb-3 text-2xs uppercase tracking-[0.25em] text-neutral-500"
              >
                How to use it
              </h2>
              <ol class="space-y-2 text-base leading-relaxed">
                <li
                  :for={{step, index} <- Enum.with_index(@guide.steps, 1)}
                  class="flex gap-3"
                >
                  <span class="w-5 shrink-0 text-neutral-400">{index}.</span>
                  <span>{step}</span>
                </li>
              </ol>
              <p id="how-to-use-source" class="mt-3 text-sm text-neutral-600 dark:text-neutral-300">
                <%= if @guide.verified_on do %>
                  Checked on
                  <time datetime={Date.to_iso8601(@guide.verified_on)}>{Calendar.strftime(
                    @guide.verified_on,
                    "%-d %B %Y"
                  )}</time>
                  against {@guide.source}. Vendor screens change.
                <% else %>
                  {UseGuide.general_note()}
                <% end %>
              </p>
            </section>

            <.connector_panel :if={connector?(@asset)} asset={@asset} />

            <div :if={@artifact} id="asset-file">
              <div class="mb-3 flex items-center justify-between">
                <h2 class="text-2xs uppercase tracking-[0.25em] text-neutral-500">
                  File · revision {@revision.number}
                </h2>
                <a
                  id="download-artifact"
                  href={~p"/assets/#{@asset.id}/revisions/#{@revision.id}/download"}
                  download
                  class="inline-flex items-center gap-2 border border-neutral-900 px-3 py-1.5 text-2xs uppercase tracking-widest transition-colors hover:bg-neutral-900 hover:text-white dark:border-neutral-100 dark:hover:bg-neutral-100 dark:hover:text-neutral-900"
                >
                  <.icon name="lucide-download" class="size-3.5" /> Download
                </a>
              </div>
              <dl class="mb-4 grid grid-cols-[6rem_1fr] gap-x-4 gap-y-1 text-sm font-light">
                <dt class="text-neutral-500">Name</dt>
                <dd id="artifact-name" class="break-all">{@artifact.filename}</dd>
                <dt class="text-neutral-500">Type</dt>
                <dd id="artifact-type">{@artifact.media_type}</dd>
                <dt class="text-neutral-500">Size</dt>
                <dd id="artifact-size">{human_size(@artifact.size_bytes)}</dd>
                <dt class="text-neutral-500">SHA-256</dt>
                <dd id="artifact-sha256" class="break-all font-mono text-xs">
                  {Base.encode16(@artifact.sha256, case: :lower)}
                </dd>
              </dl>
              <div :if={@skill} id="skill-panel" class="mt-8 mb-6 space-y-6">
                <div>
                  <h3 class="text-2xs uppercase tracking-[0.25em] text-neutral-500">Skill</h3>
                  <p id="skill-name" class="mt-1 text-lg font-light">{@skill.name}</p>
                  <p
                    id="skill-description"
                    class="text-sm font-light text-neutral-600 dark:text-neutral-400"
                  >
                    {@skill.description}
                  </p>
                </div>
                <div>
                  <h3 class="mb-1 text-2xs uppercase tracking-[0.25em] text-neutral-500">
                    Files in the archive
                  </h3>
                  <ul id="skill-files" class="font-mono text-xs">
                    <li :for={file <- @skill.files} class="flex justify-between gap-4">
                      <span class="break-all">{file.path}</span>
                      <span class="shrink-0 text-neutral-500">{human_size(file.size)}</span>
                    </li>
                  </ul>
                </div>
                <CodeComponents.code_block
                  id="skill-preview"
                  code={@skill.skill_md}
                  language={:markdown}
                  title="SKILL.md"
                />
              </div>
              <pre
                :if={@preview}
                id="artifact-preview"
                class="max-h-[32rem] overflow-auto border border-neutral-200 bg-neutral-50 p-4 font-mono text-xs leading-relaxed whitespace-pre dark:border-neutral-800 dark:bg-neutral-950"
              >{@preview.text}</pre>
              <p
                :if={@preview && @preview.truncated?}
                id="artifact-preview-truncated"
                class="mt-2 text-2xs font-light text-neutral-500"
              >
                Preview cut at 200 KB. Download the file to read all of it.
              </p>
            </div>
            <div :if={@revision && !@artifact} id="asset-content">
              <div class="mb-3 flex items-center justify-between">
                <h2 class="text-2xs uppercase tracking-[0.25em] text-neutral-500">
                  The text · revision {@revision.number}
                </h2>
                <span class="flex gap-2">
                  <a
                    id="download-content"
                    href={~p"/assets/#{@asset.id}/revisions/#{@revision.number}/download"}
                    download
                    class="inline-flex items-center gap-2 border border-neutral-900 px-3 py-1.5 text-2xs uppercase tracking-widest transition-colors hover:bg-neutral-900 hover:text-white dark:border-neutral-100 dark:hover:bg-neutral-100 dark:hover:text-neutral-900"
                  >
                    <.icon name="lucide-download" class="size-3.5" /> Download
                  </a>
                  <button
                    id="copy-content"
                    type="button"
                    phx-hook=".CopyContent"
                    data-target="asset-snippet"
                    class="inline-flex cursor-pointer items-center gap-2 border border-neutral-900 px-3 py-1.5 text-2xs uppercase tracking-widest transition-colors hover:bg-neutral-900 hover:text-white dark:border-neutral-100 dark:hover:bg-neutral-100 dark:hover:text-neutral-900"
                  >
                    <.icon name="lucide-copy" class="size-3.5" /> <span data-label>Copy</span>
                  </button>
                </span>
              </div>
              <CodeComponents.code_block
                id="asset-snippet"
                code={@revision.content}
                language={@asset.content_language}
              />
              <script :type={Phoenix.LiveView.ColocatedHook} name=".CopyContent">
                export default {
                  mounted() {
                    this.el.addEventListener("click", () => {
                      const text = document.getElementById(this.el.dataset.target).textContent
                      navigator.clipboard.writeText(text).then(() => {
                        this.pushEvent("copied", {})
                        const label = this.el.querySelector("[data-label]")
                        label.textContent = "Copied"
                        setTimeout(() => (label.textContent = "Copy"), 1500)
                      })
                    })
                  }
                }
              </script>
            </div>

            <div :if={@asset.external_url} id="asset-link">
              <h2 class="mb-3 text-2xs uppercase tracking-[0.25em] text-neutral-500">
                Where it lives
              </h2>
              <a
                id="open-link"
                href={@asset.external_url}
                target="_blank"
                rel="noopener noreferrer"
                phx-click="opened"
                class="inline-flex items-center gap-2 border border-neutral-900 px-4 py-2 text-xs uppercase tracking-wide transition-colors hover:bg-neutral-900 hover:text-white dark:border-neutral-100 dark:hover:bg-neutral-100 dark:hover:text-neutral-900"
              >
                <.icon name="lucide-external-link" class="size-4" /> Open
              </a>
              <span id="asset-link-host" class="ml-3 text-xs font-light text-neutral-500">
                {AssetLabels.host(@asset.external_url)}
              </span>
            </div>

            <div :if={@asset.usage_notes} id="asset-usage">
              <h2 class="mb-3 text-2xs uppercase tracking-[0.25em] text-neutral-500">
                Notes from the owner
              </h2>
              <p
                phx-no-format
                class="text-sm font-light leading-relaxed whitespace-pre-line text-neutral-700 dark:text-neutral-300"
              >{@asset.usage_notes}</p>
            </div>
          </div>

          <aside class="space-y-8 border-t border-neutral-200 pt-8 md:border-t-0 md:border-l md:pt-0 md:pl-8 dark:border-neutral-800">
            <form
              :if={@owner? and @asset.lifecycle != :retired}
              id="share-form"
              phx-submit="share"
              class="space-y-3"
            >
              <h2 class="text-2xs uppercase tracking-[0.25em] text-neutral-500">Who can see it</h2>
              <p :if={@my_teams == []} class="text-sm font-light text-neutral-500">
                You are not in a team yet. <.link
                  navigate={~p"/teams"}
                  class="underline underline-offset-2"
                >See teams</.link>.
              </p>
              <label :for={t <- @my_teams} class="flex items-center gap-2 text-sm font-light">
                <input
                  type="checkbox"
                  name="team_ids[]"
                  value={t.id}
                  checked={t.id in @shared_ids}
                  id={"share-team-#{t.id}"}
                  class="size-4 accent-neutral-900 dark:accent-neutral-100"
                /> Everyone in {t.name}
              </label>
              <.button :if={@my_teams != []} class="w-full">Save sharing</.button>
              <p class="text-sm text-neutral-600 dark:text-neutral-300">
                Untick every team to keep it to yourself.
              </p>
            </form>
            <div>
              <h2 class="mb-2 text-2xs uppercase tracking-[0.25em] text-neutral-500">Area</h2>
              <.link
                id="asset-category"
                navigate={~p"/discover?#{%{category: @asset.category.key}}"}
                class="text-sm font-light underline-offset-4 hover:underline"
              >
                {@asset.category.name}
              </.link>
            </div>
            <div>
              <h2 class="mb-2 text-2xs uppercase tracking-[0.25em] text-neutral-500">Made with</h2>
              <p id="asset-platform" class="text-sm font-light">{@asset.platform.name}</p>
            </div>
            <div>
              <h2 class="mb-2 text-2xs uppercase tracking-[0.25em] text-neutral-500">Runs in</h2>
              <p class="text-sm font-light">
                {AssetLabels.environment(@asset.execution_environment)}
              </p>
            </div>
            <div :if={@usage} id="asset-usage-counts">
              <h2 class="mb-2 text-2xs uppercase tracking-[0.25em] text-neutral-500">
                Last 30 days
              </h2>
              <dl class="grid grid-cols-[1fr_auto] gap-x-4 gap-y-1 text-sm font-light">
                <dt class="text-neutral-500">Views</dt>
                <dd id="usage-view" class="text-right">{@usage.view}</dd>
                <dt class="text-neutral-500">Opens</dt>
                <dd id="usage-open" class="text-right">{@usage.open}</dd>
                <dt class="text-neutral-500">Copies</dt>
                <dd id="usage-copy" class="text-right">{@usage.copy}</dd>
                <dt class="text-neutral-500">Downloads</dt>
                <dd id="usage-download" class="text-right">{@usage.download}</dd>
                <dt class="text-neutral-500">Read by an assistant</dt>
                <dd id="usage-mcp" class="text-right">{@usage.mcp}</dd>
              </dl>
              <p class="mt-2 text-sm text-neutral-600 dark:text-neutral-300">
                Clicks inside Idavoll by other people. They show interest, not that it worked or who used it.
              </p>
            </div>
            <div :if={@owner? and length(@asset.revisions) > 1} id="asset-revisions">
              <h2 class="mb-2 text-2xs uppercase tracking-[0.25em] text-neutral-500">Revisions</h2>
              <ul class="space-y-1 text-sm font-light">
                <li :for={r <- @asset.revisions}>
                  <.link
                    id={"revision-#{r.number}"}
                    patch={~p"/assets/#{@asset.id}?revision=#{r.number}"}
                    aria-current={@revision && @revision.number == r.number && "true"}
                    class={[
                      "flex justify-between gap-4 hover:underline",
                      @revision && @revision.number == r.number &&
                        "text-neutral-900 dark:text-neutral-100",
                      !(@revision && @revision.number == r.number) && "text-neutral-500"
                    ]}
                  >
                    <span>Revision {r.number}</span>
                    <span>{Calendar.strftime(r.inserted_at, "%d %b %Y")}</span>
                  </.link>
                </li>
              </ul>
            </div>
            <button
              :if={@owner?}
              type="button"
              id="leak-toggle"
              phx-click="toggle_leak"
              aria-expanded={to_string(@leak_open)}
              aria-controls="asset-redaction"
              class="flex cursor-pointer items-center gap-2 text-sm text-neutral-700 hover:text-neutral-900 dark:text-neutral-200 dark:hover:text-white"
            >
              <.icon
                name={if @leak_open, do: "lucide-chevron-down", else: "lucide-chevron-right"}
                class="size-4"
              /> Something leaked?
            </button>
            <div :if={@owner?} id="asset-redaction" hidden={!@leak_open} class="-mt-4">
              <p class="mb-3 text-sm text-neutral-600 dark:text-neutral-300">
                Pasted a password or key by mistake? Remove it from every revision here, then change it where it came from.
              </p>
              <p
                :if={@artifact && !@preview}
                id="redaction-binary-note"
                class="mb-4 max-w-xl text-xs font-light text-neutral-500"
              >
                This file is a PDF or zip archive and cannot be redacted. Retire the asset or upload a clean revision, then revoke the secret at its provider.
              </p>
              <.redact_form id="redact-form" form={@redact_form} nonce={@redact_nonce} />
              <h3 class="mt-6 mb-2 text-2xs uppercase tracking-widest text-neutral-500">
                Redaction history
              </h3>
              <.redaction_history id="redaction-history" redactions={@redactions} />
            </div>
          </aside>
        </section>
      </.page>
    </Layouts.app>
    """
  end
end
