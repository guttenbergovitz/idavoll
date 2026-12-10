defmodule Idavoll.Accounts.Scope do
  @moduledoc """
  Who is acting and through which channel. First argument of every context function
  (domain model, section 2). `user` is the Ash actor.
  """
  alias Idavoll.Accounts.User

  @type channel :: :web | :mcp | :api | :system
  @type t :: %__MODULE__{user: User.t() | nil, channel: channel(), request_id: String.t() | nil}

  defstruct user: nil, channel: :web, request_id: nil

  def for_user(user, channel \\ :web, request_id \\ nil),
    do: %__MODULE__{user: user, channel: channel, request_id: request_id}

  def anonymous(channel \\ :web), do: %__MODULE__{channel: channel}

  @doc "Ash options for this scope: the actor plus paper trail metadata (channel, request id)."
  def ash_opts(%__MODULE__{} = scope, details \\ nil) do
    metadata = %{channel: to_string(scope.channel), request_id: scope.request_id}
    metadata = if details, do: Map.put(metadata, :details, details), else: metadata
    [actor: scope.user, context: %{paper_trail_metadata: metadata}]
  end
end
