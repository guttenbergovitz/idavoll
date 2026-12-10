defmodule Idavoll.Accounts.User do
  @moduledoc """
  A person who can sign in. Plain Ecto, like the `phx.gen.auth` user in Ravner (ADR 0006).
  Production sign-in goes through OIDC, so there is no password (ADR 0003).
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @primary_key {:id, Ecto.UUID, autogenerate: [version: 7]}
  @foreign_key_type Ecto.UUID
  @timestamps_opts [type: :utc_datetime_usec]

  schema "users" do
    field :email, :string
    field :display_name, :string
    field :oidc_subject, :string
    field :role, Ecto.Enum, values: [:member, :governance_admin], default: :member
    field :status, Ecto.Enum, values: [:active, :disabled], default: :active
    timestamps()
  end

  @doc "Changeset for creating a user from verified identity data. Role is set by the caller."
  def create_changeset(user, attrs) do
    user
    |> cast(attrs, [:email, :display_name, :oidc_subject])
    |> update_change(:email, &normalize_email/1)
    |> validate_required([:email, :display_name])
    |> validate_format(:email, ~r/^[^@\s]+@[^@\s]+$/, message: "must be an email address")
    |> validate_length(:email, max: 254)
    |> validate_length(:display_name, max: 200)
    |> unique_constraint(:email)
    |> unique_constraint(:oidc_subject)
  end

  @doc "Links a provider subject to an existing user."
  def link_subject_changeset(user, subject) do
    user
    |> change(oidc_subject: subject)
    |> unique_constraint(:oidc_subject)
  end

  def active?(%__MODULE__{status: :active}), do: true
  def active?(_), do: false

  def governance_admin?(%__MODULE__{role: :governance_admin}), do: true
  def governance_admin?(_), do: false

  def normalize_email(email) when is_binary(email),
    do: email |> String.trim() |> String.downcase()

  def normalize_email(other), do: other
end
