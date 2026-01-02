defmodule PhotoShare.Notifications do
  @moduledoc """
  The Notifications context - handles Web Push subscriptions and sending notifications.
  """

  import Ecto.Query, warn: false

  alias PhotoShare.Repo
  alias PhotoShare.Notifications.PushSubscription

  # ============================================================================
  # Subscriptions
  # ============================================================================

  @doc """
  Subscribes to push notifications for an album.
  Creates a new subscription or updates an existing one.
  """
  @spec subscribe(map()) :: {:ok, PushSubscription.t()} | {:error, Ecto.Changeset.t()}
  def subscribe(attrs) do
    %PushSubscription{}
    |> PushSubscription.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace, [:p256dh_key, :auth_key, :user_agent, :updated_at]},
      conflict_target: [:album_id, :endpoint]
    )
  end

  @doc """
  Unsubscribes from push notifications for an album.
  """
  @spec unsubscribe(integer(), String.t()) :: {:ok, PushSubscription.t()} | {:error, :not_found}
  def unsubscribe(album_id, endpoint) do
    case Repo.get_by(PushSubscription, album_id: album_id, endpoint: endpoint) do
      nil -> {:error, :not_found}
      subscription -> Repo.delete(subscription)
    end
  end

  @doc """
  Checks if an endpoint is subscribed to an album.
  """
  @spec subscribed?(integer(), String.t()) :: boolean()
  def subscribed?(album_id, endpoint) do
    PushSubscription
    |> where([s], s.album_id == ^album_id and s.endpoint == ^endpoint)
    |> Repo.exists?()
  end

  @doc """
  Lists all subscriptions for an album.
  """
  @spec list_subscriptions(integer()) :: [PushSubscription.t()]
  def list_subscriptions(album_id) do
    PushSubscription
    |> where([s], s.album_id == ^album_id)
    |> Repo.all()
  end

  @doc """
  Counts subscriptions for an album.
  """
  @spec count_subscriptions(integer()) :: non_neg_integer()
  def count_subscriptions(album_id) do
    PushSubscription
    |> where([s], s.album_id == ^album_id)
    |> Repo.aggregate(:count)
  end

  @doc """
  Deletes a subscription by ID.
  Used for cleaning up expired/invalid subscriptions.
  """
  @spec delete_subscription(integer()) :: {:ok, PushSubscription.t()} | {:error, :not_found}
  def delete_subscription(subscription_id) do
    case Repo.get(PushSubscription, subscription_id) do
      nil -> {:error, :not_found}
      subscription -> Repo.delete(subscription)
    end
  end

  @doc """
  Deletes subscriptions by endpoint (for cleanup on 410 Gone responses).
  """
  @spec delete_by_endpoint(String.t()) :: {non_neg_integer(), nil}
  def delete_by_endpoint(endpoint) do
    PushSubscription
    |> where([s], s.endpoint == ^endpoint)
    |> Repo.delete_all()
  end
end

