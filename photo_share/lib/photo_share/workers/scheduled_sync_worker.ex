defmodule PhotoShare.Workers.ScheduledSyncWorker do
  @moduledoc """
  Cron worker that runs every 10 minutes to sync unsynced photos to Hetzner Storage Box.

  This worker:
  - Checks if remote storage is enabled
  - Enqueues all unsynced photos for background sync
  - Runs only when there's work to do (no-op if all synced)

  Configured via Oban's cron plugin in config.exs.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 1

  require Logger

  alias PhotoShare.Media.Storage
  alias PhotoShare.Workers.StorageSyncWorker

  @impl Oban.Worker
  def perform(_job) do
    if Storage.remote_enabled?() do
      run_sync()
    else
      Logger.debug("ScheduledSyncWorker: Remote storage not enabled, skipping")
      :ok
    end
  end

  defp run_sync do
    case StorageSyncWorker.enqueue_unsynced() do
      {:ok, 0} ->
        Logger.debug("ScheduledSyncWorker: All photos already synced")
        :ok

      {:ok, count} ->
        Logger.info("ScheduledSyncWorker: Enqueued #{count} photos for sync")
        :ok

      {:error, reason} ->
        Logger.error("ScheduledSyncWorker: Failed to enqueue sync jobs: #{inspect(reason)}")
        {:error, reason}
    end
  end
end

