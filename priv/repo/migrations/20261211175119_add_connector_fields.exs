defmodule Idavoll.Repo.Migrations.AddConnectorFields do
  @moduledoc """
  Connector and MCP server fields (spec 0011, section 3). Generated, then given check constraints.
  """

  use Ecto.Migration

  def up do
    alter table(:assets) do
      add :endpoint_url, :text
      add :auth_method, :text
      add :data_touched, :text
    end

    create constraint(:assets, :endpoint_url_must_be_http,
             check: "endpoint_url IS NULL OR endpoint_url ~* '^https?://'"
           )

    create constraint(:assets, :auth_method_must_be_known,
             check: "auth_method IS NULL OR auth_method IN ('none','oauth','token','other')"
           )
  end

  def down do
    drop constraint(:assets, :auth_method_must_be_known)
    drop constraint(:assets, :endpoint_url_must_be_http)

    alter table(:assets) do
      remove :data_touched
      remove :auth_method
      remove :endpoint_url
    end
  end
end
