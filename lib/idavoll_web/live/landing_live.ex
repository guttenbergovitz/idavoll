defmodule IdavollWeb.LandingLive do
  @moduledoc "Public landing page for visitors who are not signed in."
  use IdavollWeb, :live_view

  @cards [
    %{
      id: "create",
      icon: "lucide-square-pen",
      title: "Create",
      problem:
        "Employees now build bots, scripts, agents and apps in an afternoon. Nobody records that they exist, so nobody owns them when they break.",
      points: [
        "Register in minutes: fill in a form, paste a snippet, link an app, or ask your AI assistant.",
        "No repository, deployment or engineering skill required.",
        "Idavoll looks for similar tools first, so nobody builds the fifth expense bot.",
        "A named business owner and technical owner from day one."
      ],
      closing: "Experimental registration is deliberately light: minutes, not a review."
    },
    %{
      id: "share",
      icon: "lucide-share-2",
      title: "Share",
      problem:
        "Useful tools stay on one laptop, and teams rebuild what a colleague already made. Sharing happens in chat threads, not in a place anyone can search.",
      points: [
        "An internal marketplace written for employees, not engineers.",
        "Every card shows the owner, purpose, access needs, usage instructions and last verified date.",
        "Search, filtering and categories, with duplicate discovery.",
        "Controlled visibility: private, team or organisation."
      ],
      closing: "Sharing is a decision the owner makes, not something that happens by accident."
    },
    %{
      id: "govern",
      icon: "lucide-shield-check",
      title: "Govern",
      problem:
        "Security and compliance teams cannot review what they cannot see. Blanket bans push the work back into Shadow IT.",
      points: [
        "Controls grow with risk: a private calculator is not a bot that handles customer data.",
        "Policy decisions are deterministic and inspectable. Unknown never counts as a pass.",
        "AI can suggest a classification. It never makes the decision.",
        "Every significant action lands in an audit trail."
      ],
      closing: "Exceptions are explicit and they expire."
    }
  ]

  @impl true
  # The landing page is for people who are not signed in; everyone else starts at Find.
  def mount(_params, _session, %{assigns: %{current_scope: %{user: %{}}}} = socket),
    do: {:ok, push_navigate(socket, to: ~p"/discover")}

  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Create. Share. Govern.")
     |> assign(:cards, @cards)
     |> assign(:detail, nil)}
  end

  @impl true
  def handle_event("show_detail", %{"id" => id}, socket) do
    {:noreply, assign(socket, :detail, Enum.find(@cards, &(&1.id == id)))}
  end

  def handle_event("close_detail", _params, socket) do
    {:noreply, assign(socket, :detail, nil)}
  end

  # Client-side chains keep focus and body scroll in step with the modal.
  defp open_detail(id) do
    JS.push_focus()
    |> JS.add_class("overflow-hidden", to: "body")
    |> JS.push("show_detail", value: %{id: id})
  end

  defp close_detail do
    JS.pop_focus()
    |> JS.remove_class("overflow-hidden", to: "body")
    |> JS.push("close_detail")
  end
end
