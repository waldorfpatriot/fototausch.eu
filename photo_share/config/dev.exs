import Config

# Configure your database
config :photo_share, PhotoShare.Repo,
  username: "jonathan",
  password: "",
  hostname: "localhost",
  database: "photo_share_dev",
  stacktrace: true,
  show_sensitive_data_on_connection_error: true,
  pool_size: 10

# For development, we disable any cache and enable
# debugging and code reloading.
#
# The watchers configuration can be used to run external
# watchers to your application. For example, we can use it
# to bundle .js and .css sources.
config :photo_share, PhotoShareWeb.Endpoint,
  # Binding to loopback ipv4 address prevents access from other machines.
  # Change to `ip: {0, 0, 0, 0}` to allow access from other machines.
  http: [ip: {127, 0, 0, 1}, port: 4000],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  # Secret key base for development - generate a new one for production!
  secret_key_base: System.get_env("SECRET_KEY_BASE", "dev_secret_key_base_change_me_in_production_must_be_at_least_64_bytes"),
  watchers: [
    esbuild: {Esbuild, :install_and_run, [:photo_share, ~w(--sourcemap=inline --watch)]},
    tailwind: {Tailwind, :install_and_run, [:photo_share, ~w(--watch)]}
  ]

# Watch static and templates for browser reloading.
config :photo_share, PhotoShareWeb.Endpoint,
  live_reload: [
    patterns: [
      ~r"priv/static/(?!uploads/).*(js|css|png|jpeg|jpg|gif|svg)$",
      ~r"priv/gettext/.*(po)$",
      ~r"lib/photo_share_web/(controllers|live|components)/.*(ex|heex)$"
    ]
  ]

# Enable dev routes for dashboard and mailbox
config :photo_share, dev_routes: true

# Development admin password (set via env var or use default)
config :photo_share, :admin_password, System.get_env("ADMIN_PASSWORD", "admin")

# Do not include metadata nor timestamps in development logs
config :logger, :console, format: "[$level] $message\n"

# Set a higher stacktrace during development. Avoid configuring such
# in production as building large stacktraces may be expensive.
config :phoenix, :stacktrace_depth, 20

# Initialize plugs at runtime for faster development compilation
config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  # Include HEEx debug annotations as HTML comments in rendered markup
  debug_heex_annotations: true,
  # Enable helpful, but potentially expensive runtime checks
  enable_expensive_runtime_checks: true

# Disable swoosh api client as it is only required for production adapters.
config :swoosh, :api_client, false
