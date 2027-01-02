defmodule ArgusWeb.Router do
  use ArgusWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {ArgusWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", ArgusWeb do
    pipe_through :browser

    get "/", PageController, :home
    live "/homes", HomesListLive
    live "/homes/:slug", HomeLive
    live "/homes/:home_slug/:space_slug", SpaceLive

    live "/chat", ChatLive
    live "/settings", SettingsLive
  end

  scope "/api", ArgusWeb.Api do
    pipe_through :api
    get "/homes", HomeController, :show_homes
    get "/homes/:home_slug", HomeController, :show_home
    get "/homes/:home_slug/spaces", HomeController, :show_spaces
    get "/homes/:home_slug/spaces/:space_slug", HomeController, :show_space
    get "/homes/:home_slug/spaces/:space_slug/appliances", HomeController, :show_appliances
    get "/homes/:home_slug/spaces/:space_slug/appliances/:appliance_slug", HomeController, :show_appliance
    get "/homes/:home_slug/spaces/:space_slug/appliances/:appliance_slug/commands", HomeController, :show_appliance_commands
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:argus, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: ArgusWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
