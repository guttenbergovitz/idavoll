defmodule IdavollWeb.PlatformComponents do
  @moduledoc """
  Platform choice, the "prohibited platform" panel and the soft "under review" note of
  registration and editing (spec 0011, section 2). Same confirmation pattern as secret warnings.
  """
  use IdavollWeb, :html

  alias Idavoll.Catalogue.Errors.PlatformRisk

  @groups [
    {"AI assistants", ~w(claude chatgpt gemini microsoft-copilot)},
    {"App builders", ~w(bolt lovable replit)},
    {"Automation", ~w(zapier make n8n)},
    {"Other", ~w(idavoll other)}
  ]
  @known Enum.flat_map(@groups, &elem(&1, 1))

  @doc """
  Grouped select options. Custom platforms get their own group; `current` keeps a retired
  platform visible on an asset that already uses it.
  """
  def options(platforms, current \\ nil) do
    visible = Enum.filter(platforms, &(is_nil(&1.retired_at) or &1.id == current))
    label = fn p -> if p.retired_at, do: "#{p.name} (retired)", else: p.name end

    groups =
      for {group_label, keys} <- @groups,
          options = for(p <- visible, p.key in keys, do: {label.(p), p.id}),
          options != [],
          do: {group_label, options}

    case for(p <- visible, p.key not in @known, do: {label.(p), p.id}) do
      [] -> groups
      custom -> groups ++ [{"Custom", custom}]
    end
  end

  @doc "The `PlatformRisk` of an Ash error as `%{key:, name:}`, or nil."
  def risk(%Ash.Error.Invalid{errors: errors}) do
    case Enum.find(errors, &match?(%PlatformRisk{}, &1)) do
      %PlatformRisk{platform_key: key, platform_name: name} -> %{key: key, name: name}
      nil -> nil
    end
  end

  def risk(_error), do: nil

  @doc "The platform picked in form params, if it is one of `platforms`."
  def selected(platforms, platform_id), do: Enum.find(platforms, &(&1.id == platform_id))

  attr :risk, :map, default: nil
  attr :name, :string, required: true, doc: "form param name of the confirmation button"

  def platform_warning(assigns) do
    ~H"""
    <div
      :if={@risk}
      id="platform-warning"
      role="alert"
      class="mb-8 border border-amber-600 p-5 text-sm font-light dark:border-amber-500"
    >
      <p class="mb-3 flex items-center gap-2 text-xs uppercase tracking-wide">
        <.icon name="lucide-shield-exclamation-point" class="size-4 shrink-0" />
        {@risk.name} is a prohibited platform
      </p>
      <p class="mb-5 text-neutral-600 dark:text-neutral-400">
        Your governance team does not allow things on this platform. You can still save it; they will be able to see it. Consider another platform if one fits.
      </p>
      <div class="flex flex-wrap items-center gap-4">
        <.button id="confirm-platform-save" name={@name} value="true">Save anyway</.button>
        <button
          id="dismiss-platform-warning"
          type="button"
          phx-click="dismiss_platform_warning"
          class="cursor-pointer text-xs uppercase tracking-wide underline underline-offset-4"
        >
          Edit
        </button>
      </div>
    </div>
    """
  end

  attr :platform, :any, default: nil

  def platform_note(assigns) do
    ~H"""
    <p
      :if={@platform && @platform.status == :review}
      id="platform-note"
      class="-mt-2 mb-4 flex items-start gap-2 text-sm text-neutral-600 dark:text-neutral-300"
    >
      <.icon name="lucide-info" class="size-4 shrink-0" />
      {@platform.name} is still being reviewed by your governance team. You can register here; the rules may change.
    </p>
    """
  end
end
