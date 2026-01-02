# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :photo_share,
  ecto_repos: [PhotoShare.Repo],
  generators: [timestamp_type: :utc_datetime]

# Configures the endpoint
config :photo_share, PhotoShareWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: PhotoShareWeb.ErrorHTML, json: PhotoShareWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: PhotoShare.PubSub,
  # LiveView signing salt - will be overridden by env var in production
  live_view: [signing_salt: System.get_env("LIVE_VIEW_SIGNING_SALT", "dev_salt_change_me")]

# Configures the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :photo_share, PhotoShare.Mailer, adapter: Swoosh.Adapters.Local

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.17.11",
  photo_share: [
    args:
      ~w(js/app.js --bundle --target=es2017 --outdir=../priv/static/assets --external:/fonts/* --external:/images/*),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => Path.expand("../deps", __DIR__)}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "3.4.3",
  photo_share: [
    args: ~w(
      --config=tailwind.config.js
      --input=css/app.css
      --output=../priv/static/assets/app.css
    ),
    cd: Path.expand("../assets", __DIR__)
  ]

# Configures Elixir's Logger
config :logger, :console,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Configure Gettext default locale to German
config :photo_share, PhotoShareWeb.Gettext, default_locale: "de"

# Oban configuration for background jobs
config :photo_share, Oban,
  repo: PhotoShare.Repo,
  queues: [
    default: 10,
    storage_sync: 5,           # Queue for syncing to Storage Box
    preview_generation: 3,     # Queue for generating preview images
    push_notifications: 2      # Queue for sending push notifications
  ],
  plugins: [
    # Prune completed/cancelled/discarded jobs older than 7 days
    {Oban.Plugins.Pruner, max_age: 60 * 60 * 24 * 7},
    # Scheduled cron jobs
    {Oban.Plugins.Cron,
     crontab: [
       # Sync unsynced photos to Hetzner every 10 minutes
       {"*/10 * * * *", PhotoShare.Workers.ScheduledSyncWorker},
       # Cleanup local files for synced photos every hour
       {"0 * * * *", PhotoShare.Workers.LocalCleanupWorker}
     ]}
  ]

# Hammer rate limiting backend (ETS for single-node, use Redis for multi-node)
config :hammer,
  backend: {Hammer.Backend.ETS, [expiry_ms: 60_000 * 60 * 4, cleanup_interval_ms: 60_000 * 10]}

# Default storage configuration (overridden in runtime.exs for prod)
config :photo_share, :storage,
  mode: :local,  # :local | :remote | :hybrid
  storage_box: [],
  cache: [
    enabled: true,
    max_size_gb: 10,
    ttl_hours: 1
  ],
  # Cleanup configuration for hybrid/remote mode
  # Only deletes local originals when uploads folder exceeds size limit
  cleanup: [
    enabled: true,
    # Start cleanup when uploads folder exceeds this size (GB)
    max_size_gb: 5,
    # Delete oldest synced originals until folder is below this size (GB)
    target_size_gb: 3
  ]

# Admin password - MUST be set via environment variable in production
# For development, you can set ADMIN_PASSWORD env var or leave nil to disable admin
config :photo_share, :admin_password, System.get_env("ADMIN_PASSWORD")

# Web Push VAPID keys - generate with:
#   mix run -e 'WebPushEncryption.Gen.vapid_key() |> IO.inspect()'
# For development, you can set these env vars or leave nil to disable push notifications
config :photo_share, :vapid,
  public_key: System.get_env("VAPID_PUBLIC_KEY"),
  private_key: System.get_env("VAPID_PRIVATE_KEY"),
  subject: System.get_env("VAPID_SUBJECT", "mailto:jonathan@kutscher.club")

# web_push_encryption library config (set at runtime if VAPID keys are provided)
if System.get_env("VAPID_PUBLIC_KEY") && System.get_env("VAPID_PRIVATE_KEY") do
  config :web_push_encryption, :vapid_details,
    subject: System.get_env("VAPID_SUBJECT", "mailto:jonathan@kutscher.club"),
    public_key: System.get_env("VAPID_PUBLIC_KEY"),
    private_key: System.get_env("VAPID_PRIVATE_KEY")
end

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
