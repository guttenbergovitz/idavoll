defmodule Idavoll.Repo.Migrations.CreateUsersAndSessionTokens do
  use Ecto.Migration

  def change do
    execute "CREATE EXTENSION IF NOT EXISTS citext", ""

    create table(:users, primary_key: false) do
      add :id, :uuid, primary_key: true
      add :email, :citext, null: false
      add :display_name, :string, null: false
      # Provider subject. Null only for dev and test sign-in (ADR 0003).
      add :oidc_subject, :string
      add :role, :string, null: false, default: "member"
      add :status, :string, null: false, default: "active"
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:users, [:email])
    create unique_index(:users, [:oidc_subject])

    create constraint(:users, :role_must_be_known,
             check: "role IN ('member', 'governance_admin')"
           )

    create constraint(:users, :status_must_be_known, check: "status IN ('active', 'disabled')")

    create table(:user_session_tokens, primary_key: false) do
      add :id, :uuid, primary_key: true
      add :user_id, references(:users, type: :uuid, on_delete: :delete_all), null: false
      # SHA-256 of the token; the token itself only lives in the signed session cookie (I13).
      add :token_hash, :binary, null: false
      add :expires_at, :utc_datetime_usec, null: false
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:user_session_tokens, [:token_hash])
    create index(:user_session_tokens, [:user_id])
  end
end
