defmodule IdavollWeb.Router do
  use IdavollWeb, :router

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
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", IdavollWeb do
    pipe_through :browser

    live "/", LandingLive, :index
    live "/how-it-works", HowItWorksLive, :index
  end

  # Other scopes may use custom stacks.
  # scope "/api", IdavollWeb do
  #   pipe_through :api
  # end
end
