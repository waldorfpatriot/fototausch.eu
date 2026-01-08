defmodule PhotoShareWeb.Router do
  use PhotoShareWeb, :router

  alias PhotoShareWeb.Plugs.{AdminAuth, AlbumAuth, RateLimit, SecurityHeaders, ThemePlug}

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_cookies
    plug ThemePlug
    plug :fetch_live_flash
    plug :put_root_layout, html: {PhotoShareWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug SecurityHeaders
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  # API with session support (for authenticated uploads)
  pipeline :api_with_session do
    plug :accepts, ["json"]
    plug :fetch_session
  end

  pipeline :rate_limit_upload do
    plug RateLimit, bucket: :upload, limit: 100, period: 900_000  # 100 uploads per 15 minutes
  end

  pipeline :admin_auth do
    plug AdminAuth
  end

  pipeline :album_auth do
    plug AlbumAuth
  end

  pipeline :rate_limit_admin do
    plug RateLimit, bucket: :admin_login, limit: 5, period: 60_000
  end

  pipeline :rate_limit_album_auth do
    plug RateLimit, bucket: :album_auth, limit: 10, period: 60_000, by: :album
  end

  pipeline :rate_limit_create do
    plug RateLimit, bucket: :album_create, limit: 10, period: 3_600_000
  end

  pipeline :rate_limit_download do
    plug RateLimit, bucket: :download, limit: 50, period: 3_600_000
  end

  # Public routes
  scope "/", PhotoShareWeb do
    pipe_through :browser

    live "/", HomeLive, :index
    live "/album/:slug", AlbumLive, :show
    live "/album/:slug/auth", AlbumAuthLive, :auth
    
    # Album authentication (password submission)
    post "/album/:slug/authenticate", AlbumSessionController, :create
  end

  # Admin login (with rate limiting)
  scope "/admin", PhotoShareWeb do
    pipe_through [:browser, :rate_limit_admin]

    live "/login", AdminLoginLive, :login
    post "/login", AdminSessionController, :create
    delete "/logout", AdminSessionController, :delete
  end

  # Protected admin routes
  scope "/admin", PhotoShareWeb do
    pipe_through [:browser, :admin_auth]

    live "/", AdminLive, :index
  end

  # Photo serving routes (with album auth check)
  scope "/", PhotoShareWeb do
    pipe_through [:browser, :album_auth]

    get "/photos/:uuid", PhotoController, :show
    get "/photos/:uuid/thumb", PhotoController, :thumbnail
    get "/photos/:uuid/preview", PhotoController, :preview
  end

  # Download routes (with album auth check and rate limiting)
  scope "/", PhotoShareWeb do
    pipe_through [:browser, :album_auth, :rate_limit_download]

    get "/album/:slug/download", DownloadController, :download
  end

  # Health check endpoint
  scope "/api", PhotoShareWeb do
    pipe_through :api

    get "/health", HealthController, :check
  end

  # File upload endpoint for sequential uploads (with session for auth and rate limiting)
  scope "/api/upload", PhotoShareWeb do
    pipe_through [:api_with_session, :rate_limit_upload]

    post "/:slug", UploadController, :create
  end

  # Push notification API
  scope "/api/push", PhotoShareWeb do
    pipe_through :api

    get "/config", PushController, :config
    post "/subscribe", PushController, :subscribe
    post "/unsubscribe", PushController, :unsubscribe
    get "/status", PushController, :status
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:photo_share, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: PhotoShareWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
