defmodule Idavoll.Oauth2Server do
  @moduledoc """
  OAuth 2.1 authorisation server for MCP clients (ADR 0011, spec 0008). Dynamic client
  registration is on, client ID metadata documents are off, access tokens last 15 minutes and
  refresh tokens 30 days.
  """
  use AshAuthentication.Oauth2Server,
    otp_app: :idavoll,
    user_resource: Idavoll.Accounts.OAuthUser,
    client_resource: Idavoll.Accounts.OAuthClient,
    authorization_code_resource: Idavoll.Accounts.OAuthAuthorizationCode,
    refresh_token_resource: Idavoll.Accounts.OAuthRefreshToken,
    consent_resource: Idavoll.Accounts.OAuthConsent,
    issuer_url: {Idavoll.Oauth2Server, :setting, [:issuer_url]},
    resource_url: {Idavoll.Oauth2Server, :setting, [:resource_url]},
    signing_secret: {Idavoll.Oauth2Server, :setting, [:signing_secret]},
    scopes: ["read", "write", "manage", "offline_access"],
    access_token_lifetime: {15, :minutes},
    refresh_token_lifetime: {30, :days},
    dcr_enabled?: true,
    cimd_enabled?: false,
    clock_skew_seconds: 0,
    sign_in_path: "/sign-in"

  @doc false
  # Called by the package with the secret path and this module; resolved at call time.
  def setting(_path, _server, key) do
    case key do
      :issuer_url -> {:ok, IdavollWeb.Endpoint.url()}
      :resource_url -> {:ok, IdavollWeb.Endpoint.url() <> "/mcp"}
      :signing_secret -> Application.fetch_env(:idavoll, :oauth2_signing_secret)
    end
  end
end
