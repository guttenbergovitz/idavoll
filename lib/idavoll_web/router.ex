defmodule IdavollWeb.Router do
  use IdavollWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {IdavollWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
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
