defmodule PhotoShare.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      PhotoShareWeb.Telemetry,
      PhotoShare.Repo,
      # Theme colors ETS cache
      PhotoShareWeb.Theme.Colors,
      {DNSCluster, query: Application.get_env(:photo_share, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: PhotoShare.PubSub},
      # Start the Finch HTTP client for sending emails
      {Finch, name: PhotoShare.Finch},
      # Oban for background job processing
      {Oban, Application.fetch_env!(:photo_share, Oban)},
      # Start to serve requests, typically the last entry
      PhotoShareWeb.Endpoint
    ] ++ maybe_start_sftp_pool()

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: PhotoShare.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Only start the SFTP pool if remote storage is enabled
  defp maybe_start_sftp_pool do
    if PhotoShare.Media.SftpPool.enabled?() do
      [PhotoShare.Media.SftpPool]
    else
      []
    end
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    PhotoShareWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
