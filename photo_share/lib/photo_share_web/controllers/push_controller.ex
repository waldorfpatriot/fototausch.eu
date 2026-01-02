defmodule PhotoShareWeb.PushController do
  @moduledoc """
  Controller for Web Push subscription management.
  Handles subscribe and unsubscribe requests from the browser.
  """

  use PhotoShareWeb, :controller

  alias PhotoShare.Albums
  alias PhotoShare.Notifications
  alias PhotoShare.Notifications.WebPush

  @doc """
  Returns the VAPID public key for the client to use when subscribing.
  """
  def config(conn, _params) do
    case WebPush.public_key() do
      nil ->
        conn
        |> put_status(:service_unavailable)
        |> json(%{error: "Push notifications not configured"})

      public_key ->
        json(conn, %{public_key: public_key})
    end
  end

  @doc """
  Subscribes an endpoint to push notifications for an album.
  """
  def subscribe(conn, %{"album_id" => album_id_str} = params) do
    with {:ok, album_id} <- parse_album_id(album_id_str),
         {:ok, _album} <- fetch_album(album_id),
         {:ok, subscription_params} <- extract_subscription_params(params, conn),
         {:ok, _subscription} <- Notifications.subscribe(subscription_params) do
      json(conn, %{status: "subscribed"})
    else
      {:error, :invalid_album_id} ->
        conn
        |> put_status(:bad_request)
        |> json(%{error: "Invalid album ID"})

      {:error, :album_not_found} ->
        conn
        |> put_status(:not_found)
        |> json(%{error: "Album not found"})

      {:error, :invalid_params} ->
        conn
        |> put_status(:bad_request)
        |> json(%{error: "Missing required subscription parameters"})

      {:error, changeset} ->
        errors = format_changeset_errors(changeset)
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "Subscription failed", details: errors})
    end
  end

  @doc """
  Unsubscribes an endpoint from push notifications for an album.
  """
  def unsubscribe(conn, %{"album_id" => album_id_str, "endpoint" => endpoint}) do
    with {:ok, album_id} <- parse_album_id(album_id_str),
         {:ok, _subscription} <- Notifications.unsubscribe(album_id, endpoint) do
      json(conn, %{status: "unsubscribed"})
    else
      {:error, :invalid_album_id} ->
        conn
        |> put_status(:bad_request)
        |> json(%{error: "Invalid album ID"})

      {:error, :not_found} ->
        # Still return success - idempotent unsubscribe
        json(conn, %{status: "unsubscribed"})
    end
  end

  @doc """
  Checks if an endpoint is subscribed to an album.
  """
  def status(conn, %{"album_id" => album_id_str, "endpoint" => endpoint}) do
    with {:ok, album_id} <- parse_album_id(album_id_str) do
      subscribed = Notifications.subscribed?(album_id, endpoint)
      json(conn, %{subscribed: subscribed})
    else
      {:error, :invalid_album_id} ->
        conn
        |> put_status(:bad_request)
        |> json(%{error: "Invalid album ID"})
    end
  end

  # ============================================================================
  # Private Helpers
  # ============================================================================

  @spec parse_album_id(String.t()) :: {:ok, integer()} | {:error, :invalid_album_id}
  defp parse_album_id(album_id_str) do
    case Integer.parse(album_id_str) do
      {id, ""} -> {:ok, id}
      _ -> {:error, :invalid_album_id}
    end
  end

  @spec fetch_album(integer()) :: {:ok, Albums.Album.t()} | {:error, :album_not_found}
  defp fetch_album(album_id) do
    case Albums.get_album(album_id) do
      nil -> {:error, :album_not_found}
      album -> {:ok, album}
    end
  end

  @spec extract_subscription_params(map(), Plug.Conn.t()) :: {:ok, map()} | {:error, :invalid_params}
  defp extract_subscription_params(params, conn) do
    with {:ok, album_id} <- parse_album_id(params["album_id"]),
         endpoint when is_binary(endpoint) <- params["endpoint"],
         keys when is_map(keys) <- params["keys"],
         p256dh when is_binary(p256dh) <- keys["p256dh"],
         auth when is_binary(auth) <- keys["auth"] do
      user_agent = get_req_header(conn, "user-agent") |> List.first()

      {:ok, %{
        album_id: album_id,
        endpoint: endpoint,
        p256dh_key: p256dh,
        auth_key: auth,
        user_agent: user_agent
      }}
    else
      _ -> {:error, :invalid_params}
    end
  end

  @spec format_changeset_errors(Ecto.Changeset.t()) :: map()
  defp format_changeset_errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)
  end
end

