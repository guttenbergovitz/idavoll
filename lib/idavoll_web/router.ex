defmodule IdavollWeb.Router do
  use IdavollWeb, :router

  use AshAuthentication.Phoenix.Oauth2Server.Router

  import IdavollWeb.UserAuth,
    only: [fetch_current_scope: 2, require_authenticated_user: 2, redirect_if_signed_in: 2]

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {IdavollWeb.Layouts, :root}
    plug :protect_from_forgery

    # CSP without 'unsafe-inline' or 'unsafe-eval' (threat model T12). Literal so Sobelow can read it.
    # data: in img-src is for the icon masks embedded in app.css.
    plug :put_secure_browser_headers, %{
      "content-security-policy" =>
        "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; font-src 'self'; connect-src 'self'; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'"
    }

    plug :fetch_current_scope
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  # OAuth protocol endpoints for MCP clients (ADR 0011). Clients call them directly: no session, no CSRF.
  pipeline :oauth_api do
    plug :accepts, ["json"]
  end

  # The consent screen: a signed-in person approves a client. An anonymous visitor is sent to
  # sign-in and returns to the same authorisation request.
  pipeline :oauth_consent do
    plug :require_authenticated_user
    plug IdavollWeb.Plugs.OAuthActor
  end

  # MCP over Streamable HTTP with personal access tokens (ADR 0008). No session, no CSRF:
  # requests carry a bearer token, never a cookie.
  pipeline :mcp do
    plug IdavollWeb.Plugs.McpAuth
  end

  scope "/" do
    pipe_through [:browser, :oauth_consent]

    oauth2_server_consent_routes(
      oauth2_server: Idavoll.Oauth2Server,
      consent_view: IdavollWeb.OAuthConsentView,
      consent_router: IdavollWeb.OAuthConsentRouter
    )
  end

  # After the consent scope: the protocol forward on /oauth would otherwise swallow /oauth/authorize.
  scope "/" do
    pipe_through :oauth_api

    forward "/oauth", IdavollWeb.OAuthProtocol, oauth2_server: Idavoll.Oauth2Server

    forward "/.well-known", AshAuthentication.Phoenix.Oauth2Server.ProtocolRouter,
      oauth2_server: Idavoll.Oauth2Server,
      well_known?: true
  end

  scope "/mcp" do
    pipe_through :mcp

    forward "/", AshAi.Mcp.Router,
      tools: [
        :search_assets,
        :list_my_assets,
        :get_asset,
        :get_asset_content,
        :list_my_teams,
        :register_asset,
        :update_asset,
        :share_asset,
        :retire_asset
      ],
      otp_app: :idavoll
  end

  # Public pages. The scope is mounted so the header can show the signed-in user.
  scope "/", IdavollWeb do
    pipe_through :browser

    live_session :public, on_mount: [{IdavollWeb.UserAuth, :mount_current_scope}] do
      live "/", LandingLive, :index
      live "/how-it-works", HowItWorksLive, :index
    end

    delete "/sign-out", SessionController, :delete
    get "/auth/oidc/callback", OidcController, :callback
  end

  # Sign-in entry points, only for visitors who are not signed in yet.
  scope "/", IdavollWeb do
    pipe_through [:browser, :redirect_if_signed_in]

    get "/sign-in", SessionController, :new
    post "/dev/sign-in", SessionController, :create_dev
    get "/auth/oidc/login", OidcController, :login
  end

  # Signed-in members. Ash policies enforce the same model inside each action (ADR 0006).
  scope "/", IdavollWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :authenticated, on_mount: [{IdavollWeb.UserAuth, :require_authenticated}] do
      live "/teams", TeamsLive, :index
      live "/tokens", TokensLive, :index
      live "/discover", DiscoverLive, :index
      live "/my-apps", MyAppsLive, :index
      live "/governance", GovernanceLive, :index
      live "/governance/assets/:id", GovernanceAssetLive, :show
      live "/governance/platforms", GovernancePlatformsLive, :index
      live "/governance/categories", GovernanceCategoriesLive, :index
      live "/assets/new", RegisterLive, :new
      live "/assets/:id", AssetLive, :show
      live "/assets/:id/edit", EditAssetLive, :edit
    end

    get "/assets/:id/revisions/:number/download", DownloadController, :show
  end

  # Other scopes may use custom stacks.
  # scope "/api", IdavollWeb do
  #   pipe_through :api
  # end
end
