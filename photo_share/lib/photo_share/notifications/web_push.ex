defmodule PhotoShare.Notifications.WebPush do
  @moduledoc """
  Web Push notification sending logic.
  Uses the web_push_encryption library to send encrypted push notifications.
  """

  require Logger

  alias PhotoShare.Notifications.PushSubscription

  @type push_result :: :ok | {:error, :expired | :invalid | :server_error | term()}

  @doc """
  Sends a push notification to a subscription.
  Returns :ok on success, or {:error, reason} on failure.

  Handles common error cases:
  - 410 Gone: Subscription expired, should be deleted
  - 404 Not Found: Subscription invalid, should be deleted
  - Other errors: Transient, may retry
  """
  @spec send(PushSubscription.t(), String.t(), String.t()) :: push_result()
  def send(%PushSubscription{} = subscription, title, body) do
    with {:ok, _vapid_config} <- get_vapid_config() do
      payload = build_payload(title, body, subscription.album_id)

      subscription_info = %{
        endpoint: subscription.endpoint,
        keys: %{
          p256dh: subscription.p256dh_key,
          auth: subscription.auth_key
        }
      }

      # Pass nil for auth_token to use VAPID headers (configured via :web_push_encryption app config)
      case WebPushEncryption.send_web_push(payload, subscription_info, nil) do
        {:ok, %{status_code: status}} when status in 200..299 ->
          Logger.debug("Push notification sent successfully to #{subscription.endpoint}")
          :ok

        {:ok, %{status_code: 410}} ->
          Logger.info("Push subscription expired (410): #{subscription.endpoint}")
          {:error, :expired}

        {:ok, %{status_code: 404}} ->
          Logger.info("Push subscription not found (404): #{subscription.endpoint}")
          {:error, :invalid}

        {:ok, %{status_code: status}} when status >= 500 ->
          Logger.warning("Push server error (#{status}): #{subscription.endpoint}")
          {:error, :server_error}

        {:ok, %{status_code: status, body: body}} ->
          Logger.warning("Push failed (#{status}): #{body}")
          {:error, {:http_error, status}}

        {:error, reason} ->
          Logger.error("Push send error: #{inspect(reason)}")
          {:error, reason}
      end
    end
  end

  @doc """
  Checks if Web Push is configured and available.
  """
  @spec configured?() :: boolean()
  def configured? do
    case get_vapid_config() do
      {:ok, _} -> true
      _ -> false
    end
  end

  @doc """
  Returns the VAPID public key for client-side subscription.
  """
  @spec public_key() :: String.t() | nil
  def public_key do
    Application.get_env(:photo_share, :vapid)[:public_key]
  end

  # ============================================================================
  # Private
  # ============================================================================

  @spec get_vapid_config() :: {:ok, map()} | {:error, :not_configured}
  defp get_vapid_config do
    vapid = Application.get_env(:photo_share, :vapid, [])
    public_key = vapid[:public_key]
    private_key = vapid[:private_key]
    subject = vapid[:subject]

    if public_key && private_key && subject do
      {:ok, %{
        subject: subject,
        public_key: public_key,
        private_key: private_key
      }}
    else
      Logger.warning("VAPID keys not configured for Web Push")
      {:error, :not_configured}
    end
  end

  @spec build_payload(String.t(), String.t(), integer()) :: String.t()
  defp build_payload(title, body, album_id) do
    Jason.encode!(%{
      title: title,
      body: body,
      icon: "/images/icon-192.png",
      badge: "/images/badge-72.png",
      tag: "album-#{album_id}",
      data: %{
        album_id: album_id,
        url: "/album/#{album_id}"
      }
    })
  end
end

