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
# Default: u525698.your-storagebox.de with SSH key authentication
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
  ]

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :photo_share, PhotoShare.Repo,
    # ssl: true,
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
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://hexdocs.pm/bandit/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0},
      port: port
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :photo_share, PhotoShareWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://hexdocs.pm/plug/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :photo_share, PhotoShareWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  # ## Configuring the mailer
  #
  # In production you need to configure the mailer to use a different adapter.
  # Also, you may need to configure the Swoosh API client of your choice if you
  # are not using SMTP. Here is an example of the configuration:
  #
  #     config :photo_share, PhotoShare.Mailer,
  #       adapter: Swoosh.Adapters.Mailgun,
  #       api_key: System.get_env("MAILGUN_API_KEY"),
  #       domain: System.get_env("MAILGUN_DOMAIN")
  #
  # For this example you need include a HTTP client required by Swoosh API client.
  # Swoosh supports Hackney and Finch out of the box:
  #
  #     config :swoosh, :api_client, Swoosh.ApiClient.Hackney
  #
  # See https://hexdocs.pm/swoosh/Swoosh.html#module-installation for details.
end
