defmodule IdavollWeb.SecretWarningComponents do
  @moduledoc """
  The "this looks like a secret" panel of registration and editing (spec 0009, section 3).
  It lists field and pattern names only, never the matched text.
  """
  use IdavollWeb, :html

  alias Idavoll.Catalogue.Errors.SecretRisk

  @fields %{
    title: "Name",
    summary: "What is it for?",
    usage_notes: "How do people use it?",
    execution_notes: "Execution notes",
    external_url: "Link",
    content: "Snippet",
    file: "File",
    filename: "File name",
    access_methods: "Access methods",
    prerequisites: "What do they need first?"
  }

  @patterns %{
    aws_access_key_id: "AWS access key id",
    github_token: "GitHub token",
    slack_token: "Slack token",
    stripe_key: "Stripe key",
    anthropic_key: "Anthropic API key",
    openai_key: "OpenAI API key",
    pem_private_key: "private key block",
    jwt: "JSON Web Token",
    credential_assignment: "password, secret or token assignment"
  }

  @doc "The hits of a `SecretRisk` error inside an Ash error, or `[]`."
  def hits(%Ash.Error.Invalid{errors: errors}) do
    case Enum.find(errors, &match?(%SecretRisk{}, &1)) do
      %SecretRisk{hits: hits} -> hits
      nil -> []
    end
  end

  def hits(_error), do: []

  attr :hits, :list, required: true
  attr :name, :string, required: true, doc: "form param name of the confirmation button"

  def secret_warning(assigns) do
    assigns = assign(assigns, fields: @fields, patterns: @patterns)

    ~H"""
    <div
      :if={@hits != []}
      id="secret-warning"
      role="alert"
      class="mb-8 border border-amber-600 p-5 text-sm font-light dark:border-amber-500"
    >
      <p class="mb-3 flex items-center gap-2 text-xs uppercase tracking-wide">
        <.icon name="lucide-shield-exclamation-point" class="size-4 shrink-0" />
        This looks like it contains a secret
      </p>
      <ul class="mb-3 list-disc space-y-1 pl-5">
        <li :for={{field, pattern} <- @hits}>
          {Map.get(@fields, field, to_string(field))}: {Map.get(
            @patterns,
            pattern,
            to_string(pattern)
          )}
        </li>
      </ul>
      <p class="mb-5 text-neutral-600 dark:text-neutral-400">
        Revoke the key at its provider; removing it here does not make it safe. People you share with can read what you save.
      </p>
      <div class="flex flex-wrap items-center gap-4">
        <.button id="confirm-secret-save" name={@name} value="true">Save anyway</.button>
        <button
          id="dismiss-secret-warning"
          type="button"
          phx-click="dismiss_secret_warning"
          class="cursor-pointer text-xs uppercase tracking-wide underline underline-offset-4"
        >
          Edit
        </button>
      </div>
    </div>
    """
  end
end
