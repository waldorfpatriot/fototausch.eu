defmodule PhotoShare.Workers.PushNotificationWorker do
  @moduledoc """
  Background worker to send push notifications for album updates.
  Uses Oban for reliable job processing with debouncing.

  This worker handles:
  - Sending batch notifications when photos are synced
  - Cleaning up expired subscriptions
  - Debouncing to avoid notification spam
  """

  use Oban.Worker,
    queue: :push_notifications,
    max_attempts: 3,
    unique: [period: 300, keys: [:album_id]]  # Debounce: one notification per album per 5 min

  require Logger

  alias PhotoShare.Albums
  alias PhotoShare.Notifications
  alias PhotoShare.Notifications.WebPush

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"album_id" => album_id, "photo_count" => photo_count}}) do
    unless WebPush.configured?() do
      Logger.debug("PushNotificationWorker: Web Push not configured, skipping")
      :ok
    else
      send_notifications(album_id, photo_count)
    end
  end

  @doc """
  Enqueues a push notification job for an album.
  The job is uniquely keyed by album_id with a 5-minute debounce period.
  """
  @spec enqueue(integer(), non_neg_integer()) :: {:ok, Oban.Job.t()} | {:error, term()}
  def enqueue(album_id, photo_count \\ 1) do
    %{album_id: album_id, photo_count: photo_count}
    |> new()
    |> Oban.insert()
  end

  # ============================================================================
  # Private
  # ============================================================================

  @spec send_notifications(integer(), non_neg_integer()) :: :ok
  defp send_notifications(album_id, photo_count) do
    album = Albums.get_album(album_id)

    if is_nil(album) do
      Logger.warning("PushNotificationWorker: Album #{album_id} not found")
      :ok
    else
      subscriptions = Notifications.list_subscriptions(album_id)
      subscription_count = length(subscriptions)

      if subscription_count == 0 do
        Logger.debug("PushNotificationWorker: No subscriptions for album #{album_id}")
        :ok
      else
        Logger.info("PushNotificationWorker: Sending #{subscription_count} notifications for album #{album_id}")

        title = format_album_name(album.slug)
        body = format_notification_body(photo_count)

        results =
          subscriptions
          |> Task.async_stream(
            fn sub -> {sub, WebPush.send(sub, title, body)} end,
            max_concurrency: 10,
            timeout: 30_000
          )
          |> Enum.map(fn {:ok, result} -> result end)

        # Clean up expired/invalid subscriptions
        cleanup_failed_subscriptions(results)

        :ok
      end
    end
  end

  @spec cleanup_failed_subscriptions([{Notifications.PushSubscription.t(), WebPush.push_result()}]) :: :ok
  defp cleanup_failed_subscriptions(results) do
    Enum.each(results, fn
      {sub, {:error, :expired}} ->
        Logger.info("Removing expired subscription: #{sub.id}")
        Notifications.delete_subscription(sub.id)

      {sub, {:error, :invalid}} ->
        Logger.info("Removing invalid subscription: #{sub.id}")
        Notifications.delete_subscription(sub.id)

      _ ->
        :ok
    end)
  end

  @spec format_album_name(String.t()) :: String.t()
  defp format_album_name(slug) do
    slug
    |> String.replace("-", " ")
    |> String.split()
    |> Enum.map_join(" ", &String.capitalize/1)
  end

  @spec format_notification_body(non_neg_integer()) :: String.t()
  defp format_notification_body(1), do: "1 new photo has been added"
  defp format_notification_body(count), do: "#{count} new photos have been added"
end

