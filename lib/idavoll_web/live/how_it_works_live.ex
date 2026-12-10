defmodule IdavollWeb.HowItWorksLive do
  @moduledoc "Public explainer page with small interactive diagrams."
  use IdavollWeb, :live_view

  @journey [
    %{
      id: "register",
      icon: "lucide-file-plus",
      title: "Register",
      you:
        "Fill in a short form, paste a snippet, link an app hosted elsewhere, or ask your AI assistant to do it.",
      idavoll:
        "Records it under your name with its purpose, how to use it and what access it needs. Looks for similar assets first."
    },
    %{
      id: "share",
      icon: "lucide-users",
      title: "Share",
      you: "Choose who can see it: only you, or one of your teams.",
      idavoll: "Enforces that visibility and keeps a history of every change."
    },
    %{
      id: "discover",
      icon: "lucide-search",
      title: "Discover",
      you: "Search or browse the marketplace by what you want to get done.",
      idavoll: "Shows only what you may see, with owner, purpose and when it was last updated."
    },
    %{
      id: "use",
      icon: "lucide-door-open",
      title: "Use",
      you:
        "Follow the documented way in: open the link, copy the snippet, follow the steps, or ask the owner for access.",
      idavoll:
        "Shows the prerequisites, such as a licence or a group. It does not run, host or install the asset."
    },
    %{
      id: "oversee",
      icon: "lucide-scroll-text",
      title: "Oversee",
      you: "Governance administrators can see every asset and its history.",
      idavoll: "Records who registered, changed or shared what, and by which method."
    }
  ]

  @ways [
    %{
      id: "form",
      icon: "lucide-file-pen-line",
      label: "Web form",
      later: false,
      provide: "A name, what it is for, how to use it, and what access it needs.",
      needs: "Nothing else. No repository, no deployment, no assistant."
    },
    %{
      id: "snippet",
      icon: "lucide-code-xml",
      label: "Pasted snippet",
      later: false,
      provide: "Text you paste: a script, a prompt, a query, a configuration.",
      needs: "Nothing else. Idavoll stores it as text and never runs it."
    },
    %{
      id: "link",
      icon: "lucide-link",
      label: "External link",
      later: false,
      provide: "The address of something hosted elsewhere, plus how to get in.",
      needs: "Only the link. Idavoll does not copy or fetch what is behind it."
    },
    %{
      id: "assistant",
      icon: "lucide-bot",
      label: "AI assistant (MCP)",
      later: false,
      provide: "Your assistant prepares the same details and submits them for you.",
      needs: "An assistant that speaks MCP. It is one way in, not the only way."
    },
    %{
      id: "upload",
      icon: "lucide-upload",
      label: "File upload",
      later: true,
      provide: "A file or artifact stored by Idavoll, with versions.",
      needs: "Planned. Uploaded files will be treated as untrusted."
    },
    %{
      id: "repo",
      icon: "lucide-git-branch",
      label: "Repository import",
      later: true,
      provide: "A reference to a repository, imported on request.",
      needs: "Planned. Repositories stay optional."
    },
    %{
      id: "api",
      icon: "lucide-plug",
      label: "API and discovery",
      later: true,
      provide: "Registration from other systems, or discovery of existing assets.",
      needs: "Planned."
    }
  ]

  @kinds [
    %{
      id: "web_app",
      icon: "lucide-app-window",
      label: "Web app",
      name: "Expense checker",
      methods: ["Open link"],
      prerequisites: ["Single sign-on account", "Member of the Finance group"]
    },
    %{
      id: "script",
      icon: "lucide-square-terminal",
      label: "Script",
      name: "Weekly report script",
      methods: ["Copy content", "Download"],
      prerequisites: ["Python 3.11 on your machine", "Read access to the shared drive"]
    },
    %{
      id: "prompt",
      icon: "lucide-message-square-text",
      label: "Prompt or LLM artifact",
      name: "Contract summary prompt",
      methods: ["Copy content", "Open link"],
      prerequisites: ["Account on the AI platform", "Licence or seat on that platform"]
    },
    %{
      id: "bot",
      icon: "lucide-bot-message-square",
      label: "Bot",
      name: "Onboarding helper bot",
      methods: ["Join or invite"],
      prerequisites: ["Member of the chat workspace", "Invite to the channel"]
    },
    %{
      id: "mcp",
      icon: "lucide-plug-zap",
      label: "MCP server",
      name: "Internal docs search",
      methods: ["Connect"],
      prerequisites: ["An assistant that supports MCP", "Network access, for example VPN"]
    },
    %{
      id: "extension",
      icon: "lucide-puzzle",
      label: "Browser extension",
      name: "Ticket helper",
      methods: ["Follow instructions"],
      prerequisites: ["Managed browser", "Permission to install extensions"]
    }
  ]

  @selects %{
    "compare" => {:compare, ~w(before after)},
    "journey" => {:journey, Enum.map(@journey, & &1.id)},
    "way" => {:way, Enum.map(@ways, & &1.id)},
    "kind" => {:kind, Enum.map(@kinds, & &1.id)}
  }

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "How it works")
     |> assign(:journey_steps, @journey)
     |> assign(:ways, @ways)
     |> assign(:kinds, @kinds)
     |> assign(:compare, "before")
     |> assign(:journey, "register")
     |> assign(:way, "form")
     |> assign(:kind, "web_app")}
  end

  @impl true
  def handle_event("select", %{"group" => group, "id" => id}, socket) do
    case @selects do
      %{^group => {key, allowed}} ->
        {:noreply, if(id in allowed, do: assign(socket, key, id), else: socket)}

      _ ->
        {:noreply, socket}
    end
  end

  defp find(list, id), do: Enum.find(list, &(&1.id == id))

  # --- Page-local components. Promote to a shared module once a second page needs them. ---

  @focus "focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-neutral-900 dark:focus-visible:outline-neutral-100"

  attr :group, :string, required: true
  attr :id, :string, required: true
  attr :selected, :string, required: true
  slot :inner_block, required: true

  defp choice(assigns) do
    assigns = assign(assigns, :focus, @focus)

    ~H"""
    <button
      id={"#{@group}-#{@id}"}
      type="button"
      phx-click="select"
      phx-value-group={@group}
      phx-value-id={@id}
      aria-pressed={to_string(@selected == @id)}
      class={[
        "cursor-pointer border px-4 py-2 text-xs uppercase tracking-wide transition-colors",
        @focus,
        @selected == @id &&
          "border-neutral-900 bg-neutral-900 text-white dark:border-neutral-100 dark:bg-neutral-100 dark:text-neutral-900",
        @selected != @id &&
          "border-neutral-200 text-neutral-500 hover:border-neutral-400 dark:border-neutral-700 dark:hover:border-neutral-500"
      ]}
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  attr :group, :string, required: true
  attr :item, :map, required: true, doc: "needs :id, :icon and :label or :title"
  attr :selected, :string, required: true
  attr :index, :integer, default: nil
  attr :planned, :boolean, default: false
  attr :class, :any, default: nil

  defp tab_tile(assigns) do
    assigns =
      assigns
      |> assign(:focus, @focus)
      |> assign(:on, assigns.selected == assigns.item.id)
      |> assign(:label, Map.get(assigns.item, :label) || assigns.item.title)

    ~H"""
    <button
      id={"#{@group}-#{@item.id}"}
      type="button"
      phx-click="select"
      phx-value-group={@group}
      phx-value-id={@item.id}
      aria-pressed={to_string(@on)}
      class={[
        "group relative flex min-h-28 cursor-pointer flex-col justify-between gap-4 p-5 text-left transition-colors",
        @focus,
        @class,
        @on && "bg-neutral-50 dark:bg-neutral-800",
        !@on && "bg-white hover:bg-neutral-50 dark:bg-neutral-900 dark:hover:bg-neutral-800/60"
      ]}
    >
      <span
        aria-hidden="true"
        class={[
          "absolute inset-x-0 top-0 h-px transition-colors",
          @on && "bg-neutral-900 dark:bg-neutral-100",
          !@on && "bg-transparent"
        ]}
      ></span>
      <span class="flex items-center justify-between">
        <.icon
          name={@item.icon}
          class={[
            "size-5 transition-colors",
            @on && "text-neutral-900 dark:text-neutral-100",
            !@on && "text-neutral-400 group-hover:text-neutral-600 dark:group-hover:text-neutral-300",
            @planned && "opacity-50"
          ]}
        />
        <span :if={@index} class="text-2xs tracking-widest text-neutral-400">0{@index}</span>
      </span>
      <span class="flex flex-col gap-1">
        <span class={[
          "text-xs uppercase tracking-wide",
          @on && "text-neutral-900 dark:text-neutral-100",
          !@on && "text-neutral-500",
          @planned && "opacity-60"
        ]}>
          {@label}
        </span>
        <span :if={@planned} class="text-2xs uppercase tracking-widest text-neutral-400">
          Planned
        </span>
      </span>
    </button>
    """
  end

  attr :class, :string, default: nil
  slot :inner_block, required: true

  defp tile_grid(assigns) do
    ~H"""
    <ul class={[
      "grid grid-cols-1 gap-px border border-neutral-200 bg-neutral-200 dark:border-neutral-800 dark:bg-neutral-800",
      @class
    ]}>
      {render_slot(@inner_block)}
    </ul>
    """
  end

  attr :icon, :string, required: true
  attr :title, :string, required: true
  attr :planned, :boolean, default: false
  slot :inner_block, required: true

  defp tile(assigns) do
    ~H"""
    <li class="flex flex-col bg-white p-6 dark:bg-neutral-900">
      <.icon name={@icon} class="mb-5 size-5 text-neutral-400" />
      <p class="mb-2 text-base font-normal">{@title}</p>
      <p class="mb-6 flex-1 text-sm font-light leading-relaxed text-neutral-500 dark:text-neutral-400">
        {render_slot(@inner_block)}
      </p>
      <div><.status_pill planned={@planned} /></div>
    </li>
    """
  end

  attr :title, :string, required: true
  slot :inner_block, required: true

  defp section_intro(assigns) do
    ~H"""
    <h2 class="mb-4 text-2xl font-thin tracking-tight">{@title}</h2>
    <p class="mb-8 max-w-xl text-sm font-light leading-relaxed text-neutral-500 dark:text-neutral-400">
      {render_slot(@inner_block)}
    </p>
    """
  end

  attr :class, :string, default: "mb-6"
  slot :inner_block, required: true

  defp eyebrow(assigns) do
    ~H"""
    <p class={["text-2xs font-normal uppercase tracking-[0.25em] text-neutral-500", @class]}>
      {render_slot(@inner_block)}
    </p>
    """
  end

  slot :inner_block, required: true

  defp mock_frame(assigns) do
    ~H"""
    <div class="flex flex-col gap-4 border border-neutral-200 p-6 dark:border-neutral-700">
      {render_slot(@inner_block)}
    </div>
    """
  end

  slot :inner_block, required: true

  defp mock_label(assigns) do
    ~H"""
    <span class="text-2xs uppercase tracking-widest text-neutral-400">{render_slot(@inner_block)}</span>
    """
  end

  attr :icon, :string, default: nil
  attr :strong, :boolean, default: false
  slot :inner_block, required: true

  defp mock_chip(assigns) do
    ~H"""
    <span class={[
      "inline-flex items-center gap-2 border px-3 py-1.5 text-2xs uppercase tracking-widest",
      @strong && "border-neutral-900 dark:border-neutral-100",
      !@strong && "border-neutral-300 text-neutral-500 dark:border-neutral-600"
    ]}>
      <.icon :if={@icon} name={@icon} class="size-3.5" />
      {render_slot(@inner_block)}
    </span>
    """
  end

  attr :icon, :string, required: true
  attr :name, :string, required: true
  attr :detail, :string, required: true
  attr :meta, :string, required: true

  defp mini_card(assigns) do
    ~H"""
    <div class="flex flex-col gap-3 border border-neutral-200 p-5 dark:border-neutral-700">
      <.icon name={@icon} class="size-5 text-neutral-400" />
      <span class="text-sm font-normal">{@name}</span>
      <span class="flex-1 text-xs font-light text-neutral-500">{@detail}</span>
      <span class="text-2xs uppercase tracking-widest text-neutral-400">{@meta}</span>
      <span class="inline-flex items-center gap-2 text-2xs uppercase tracking-widest text-neutral-600 dark:text-neutral-300">
        How to use <.icon name="lucide-arrow-right" class="size-3.5" />
      </span>
    </div>
    """
  end

  attr :planned, :boolean, default: false

  defp status_pill(assigns) do
    ~H"""
    <span class={[
      "inline-block border px-2 py-0.5 text-2xs uppercase tracking-widest",
      !@planned && "border-neutral-400 text-neutral-600 dark:border-neutral-500 dark:text-neutral-300",
      @planned && "border-dashed border-neutral-300 text-neutral-400 dark:border-neutral-700"
    ]}>
      {if @planned, do: "Planned", else: "First release"}
    </span>
    """
  end
end
