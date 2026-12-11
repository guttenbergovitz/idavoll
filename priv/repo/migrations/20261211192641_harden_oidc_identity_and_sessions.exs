defmodule Idavoll.Repo.Migrations.HardenOidcIdentityAndSessions do
  @moduledoc """
  Security review 0001: F14 (the provider subject is only unique together with its issuer) and
  F6 (sessions get an idle timeout and a way to purge expired rows).

  Existing users with a subject get the issuer from `OIDC_ISSUER` when it is set while migrating.
  Otherwise the issuer is stored the next time that person signs in.
  """
  use Ecto.Migration

  def up do
    alter table(:users) do
      add :oidc_issuer, :string
    end

    if issuer = System.get_env("OIDC_ISSUER") do
      execute(fn ->
        repo().query!("UPDATE users SET oidc_issuer = $1 WHERE oidc_subject IS NOT NULL", [
          String.trim_trailing(issuer, "/")
        ])
      end)
    end

    drop unique_index(:users, [:oidc_subject])
    create unique_index(:users, [:oidc_issuer, :oidc_subject])

    alter table(:user_session_tokens) do
      add :last_seen_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
    end

    create index(:user_session_tokens, [:expires_at])
  end

  def down do
    drop index(:user_session_tokens, [:expires_at])

    alter table(:user_session_tokens) do
      remove :last_seen_at
    end

    drop unique_index(:users, [:oidc_issuer, :oidc_subject])
    create unique_index(:users, [:oidc_subject])

    alter table(:users) do
      remove :oidc_issuer
    end
  end
end
