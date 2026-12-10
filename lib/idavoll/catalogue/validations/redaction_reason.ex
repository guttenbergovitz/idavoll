defmodule Idavoll.Catalogue.Validations.RedactionReason do
  @moduledoc false
  use Ash.Resource.Validation

  @impl true
  def validate(changeset, _opts, context) do
    secret = Ash.Changeset.get_argument(changeset, :secret)
    owner_id = Ash.Changeset.get_attribute(changeset, :owner_id)
    actor_id = actor_id(context)
    reason = Ash.Changeset.get_argument(changeset, :reason)

    with :ok <- validate_secret(secret) do
      validate_reason(actor_id, owner_id, reason, secret)
    end
  end

  defp validate_secret(secret) when is_binary(secret) and byte_size(secret) > 0 do
    if String.length(secret) >= 6,
      do: :ok,
      else: {:error, field: :secret, message: "must be at least 6 characters"}
  end

  defp validate_secret(_secret),
    do: {:error, field: :secret, message: "must be at least 6 characters"}

  defp validate_reason(actor_id, owner_id, reason, secret) do
    cond do
      is_binary(reason) and String.contains?(reason, secret) ->
        {:error, field: :reason, message: "must not contain the secret"}

      actor_id == owner_id ->
        :ok

      is_binary(reason) and String.length(reason) >= 10 ->
        :ok

      true ->
        {:error, field: :reason, message: "must be at least 10 characters"}
    end
  end

  defp actor_id(context) do
    case Map.get(context, :actor) do
      %{id: id} -> id
      _ -> nil
    end
  end
end
