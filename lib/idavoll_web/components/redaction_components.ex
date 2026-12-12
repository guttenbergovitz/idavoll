defmodule IdavollWeb.RedactionComponents do
  @moduledoc """
  Shared pieces of the "Redact a secret" journey (spec 0007, section 5): the form and the
  append-only history. Neither ever renders the secret or the recorded reason.
  """
  use IdavollWeb, :html

  alias Idavoll.Accounts
  alias Idavoll.Accounts.User

  attr :id, :string, required: true
  attr :form, Phoenix.HTML.Form, required: true
  attr :reason_required, :boolean, default: false
  attr :nonce, :integer, default: 0

  @doc "The password-type secret field is never echoed back."
  def redact_form(assigns) do
    ~H"""
    <.form for={@form} id={@id} phx-submit="redact" class="max-w-xl">
      <.input
        field={@form[:secret]}
        id={"#{@id}-secret-#{@nonce}"}
        type="password"
        label="Secret to remove"
        autocomplete="off"
        required
      />
      <.input
        field={@form[:redaction_reason]}
        id={"#{@id}-reason-#{@nonce}"}
        type="text"
        label={if @reason_required, do: "Reason (at least 10 characters)", else: "Reason (optional)"}
        autocomplete="off"
        required={@reason_required}
      />
      <p class="mb-4 text-sm text-neutral-600 dark:text-neutral-300">
        Every exact occurrence in this asset is replaced, including earlier revisions and history. This cannot be undone. It does not reach backups or copies people already downloaded, so revoke the secret at its provider as well.
      </p>
      <.button id={"#{@id}-button"} variant="primary">
        <.icon name="lucide-eraser" class="size-4" /> Redact
      </.button>
    </.form>
    """
  end

  attr :id, :string, required: true
  attr :redactions, :list, required: true

  def redaction_history(assigns) do
    ~H"""
    <div id={@id}>
      <p :if={@redactions == []} class="text-sm font-light text-neutral-500">
        Nothing has been redacted.
      </p>
      <ol :if={@redactions != []} class="space-y-3">
        <li
          :for={redaction <- @redactions}
          id={"#{@id}-#{redaction.id}"}
          class="border-b border-neutral-200 pb-3 text-sm font-light dark:border-neutral-800"
        >
          <p>{actor_name(redaction.actor_id)} · {total(redaction)} replacements</p>
          <p class="mt-1 text-2xs text-neutral-500">
            <time datetime={DateTime.to_iso8601(redaction.inserted_at)}>
              {Calendar.strftime(redaction.inserted_at, "%d %b %Y, %H:%M UTC")}
            </time>
            · {redaction.channel}
          </p>
        </li>
      </ol>
    </div>
    """
  end

  @doc "Number of replacements recorded across all locations."
  def total(%{replacements: replacements}), do: replacements |> Map.values() |> Enum.sum()

  @doc "Flash text for a finished redaction. Counts only, never the secret."
  def count_message(%{replacements: replacements}) do
    case replacements |> Map.values() |> Enum.sum() do
      1 -> "1 replacement made."
      count -> "#{count} replacements made."
    end
  end

  @doc "A flash for a failed redaction that cannot echo the secret."
  def error_message(:no_match), do: "That text was not found in this asset."

  def error_message(%Ash.Error.Invalid{errors: errors}), do: invalid_message(errors)
  def error_message(%Ash.Changeset{errors: errors}), do: invalid_message(errors)
  def error_message(_), do: "That could not be redacted."

  defp invalid_message(errors) do
    cond do
      Enum.any?(errors, &(to_string(Map.get(&1, :message)) =~ "so nothing was changed")) ->
        "Redacting that would make the files too large (16 MB each, 64 MB per asset), so nothing was changed."

      Enum.any?(errors, &(Map.get(&1, :field) == :secret)) ->
        "The secret must be at least 6 characters."

      Enum.any?(errors, &(Map.get(&1, :field) == :reason)) ->
        "Give a reason of at least 10 characters that does not contain the secret."

      true ->
        "That could not be redacted."
    end
  end

  def empty_form, do: to_form(%{"secret" => "", "redaction_reason" => ""}, as: :redact)

  defp actor_name(id) do
    case Accounts.get_user(id) do
      %User{display_name: name} -> name
      _ -> "Unknown user"
    end
  end
end
