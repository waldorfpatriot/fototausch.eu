import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/photo_share start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :photo_share, PhotoShareWeb.Endpoint, server: true
end

# ============================================================================
# Storage Configuration
# ============================================================================
# Configure storage mode and Hetzner Storage Box connection
# Environment variables:
#   STORAGE_MODE          - "local" | "remote" | "hybrid" (default: "hybrid")
#   STORAGE_BOX_PASSWORD  - SFTP password (optional, uses SSH keys by default)
#   STORAGE_BOX_KEY_PATH  - Path to SSH private key (optional, uses ~/.ssh/id_rsa)
#   STORAGE_BOX_BASE_PATH - default: "/home"

storage_mode =
  case System.get_env("STORAGE_MODE", "hybrid") do
    "local" -> :local
    "remote" -> :remote
    _ -> :hybrid
  end

# Hetzner Storage Box configuration
# NOTE: For production, set STORAGE_BOX_HOST and STORAGE_BOX_USER via environment variables
storage_box_config = [
  host: System.get_env("STORAGE_BOX_HOST", "u525698.your-storagebox.de"),
  port: System.get_env("STORAGE_BOX_PORT", "22") |> String.to_integer(),
  username: System.get_env("STORAGE_BOX_USER", "u525698"),
  # SSH key authentication (preferred) - set password to nil to use keys
  password: System.get_env("STORAGE_BOX_PASSWORD"),
  key_path: System.get_env("STORAGE_BOX_KEY_PATH", "~/.ssh/hetzner_storage_box"),
  base_path: System.get_env("STORAGE_BOX_BASE_PATH", "/home"),
  pool_size: System.get_env("STORAGE_BOX_POOL_SIZE", "5") |> String.to_integer(),
  max_overflow: System.get_env("STORAGE_BOX_MAX_OVERFLOW", "2") |> String.to_integer()
]

config :photo_share, :storage,
  mode: storage_mode,
  storage_box: storage_box_config,
  cache: [
    enabled: true,
    max_size_gb: System.get_env("CACHE_MAX_SIZE_GB", "10") |> String.to_integer(),
    ttl_hours: System.get_env("CACHE_TTL_HOURS", "1") |> String.to_integer()
  ],
  # Cleanup configuration - deletes local originals when storage exceeds limit
  # Only active in hybrid/remote mode; files are fetched from Hetzner on-demand
  cleanup: [
    enabled: System.get_env("CLEANUP_ENABLED", "true") == "true",
    # Start cleanup when uploads folder exceeds this size (GB)
    max_size_gb: System.get_env("CLEANUP_MAX_SIZE_GB", "5") |> String.to_integer(),
    # Delete oldest synced originals until folder is below this size (GB)
    target_size_gb: System.get_env("CLEANUP_TARGET_SIZE_GB", "3") |> String.to_integer()
  ]

# ============================================================================
# Production Configuration
# ============================================================================
if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  # Database configuration with SSL for production
  config :photo_share, PhotoShare.Repo,
    ssl: System.get_env("DATABASE_SSL", "true") == "true",
    ssl_opts: [verify: :verify_none],
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"
  port = String.to_integer(System.get_env("PORT") || "4000")

  config :photo_share, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :photo_share, PhotoShareWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      ip: {0, 0, 0, 0, 0, 0, 0, 0},
      port: port
    ],
    secret_key_base: secret_key_base,
    # Force HTTPS with HSTS in production
    force_ssl: [hsts: true]

  # Admin password MUST be set in production
  admin_password = System.get_env("ADMIN_PASSWORD")

  if is_nil(admin_password) or admin_password == "" do
    raise """
    environment variable ADMIN_PASSWORD is missing.
    Set a strong password (16+ characters) for admin access.
    """
  end

  config :photo_share, :admin_password, admin_password

  # LiveView signing salt for production
  live_view_salt =
    System.get_env("LIVE_VIEW_SIGNING_SALT") ||
      raise """
      environment variable LIVE_VIEW_SIGNING_SALT is missing.
      You can generate one by calling: mix phx.gen.secret 32
      """

  config :photo_share, PhotoShareWeb.Endpoint, live_view: [signing_salt: live_view_salt]

  # Web Push VAPID keys for production
  # Generate with: mix run -e 'WebPushEncryption.Gen.vapid_key() |> IO.inspect()'
  vapid_public = System.get_env("VAPID_PUBLIC_KEY")
  vapid_private = System.get_env("VAPID_PRIVATE_KEY")
  vapid_subject = System.get_env("VAPID_SUBJECT")

  if vapid_public && vapid_private do
    vapid_sub = vapid_subject || "mailto:jonathan@kutscher.club"

    config :photo_share, :vapid,
      public_key: vapid_public,
      private_key: vapid_private,
      subject: vapid_sub

    # Configure web_push_encryption library
    config :web_push_encryption, :vapid_details,
      subject: vapid_sub,
      public_key: vapid_public,
      private_key: vapid_private
  end
end
