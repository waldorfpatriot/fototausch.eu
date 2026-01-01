defmodule PhotoShareWeb.Plugs.RateLimit do
  @moduledoc """
  Rate limiting plug using Hammer.
  
  Provides different rate limits for different route types:
  - Admin login: 5 attempts per minute
  - Album password: 10 attempts per minute per album
  - Album creation: 10 per hour per IP
  - Photo uploads: 100 per hour per album
  - Downloads: 50 per hour per IP
  """

  import Plug.Conn
  require Logger

  @doc """
  Initialize the rate limit plug with options.
  
  Options:
    - :bucket - The rate limit bucket name (atom)
    - :limit - Maximum number of requests
    - :period - Time period in milliseconds
    - :by - How to identify the requester (:ip, :album, :session)
  """
  def init(opts) do
    %{
      bucket: Keyword.fetch!(opts, :bucket),
      limit: Keyword.fetch!(opts, :limit),
      period: Keyword.fetch!(opts, :period),
      by: Keyword.get(opts, :by, :ip)
    }
  end

  def call(conn, %{bucket: bucket, limit: limit, period: period, by: by}) do
    key = build_key(conn, bucket, by)

    case Hammer.check_rate(key, period, limit) do
      {:allow, _count} ->
        conn

      {:deny, retry_after} ->
        Logger.warning("Rate limit exceeded for #{key}")
        
        conn
        |> put_resp_header("retry-after", Integer.to_string(div(retry_after, 1000)))
        |> send_resp(429, "Too many requests. Please try again later.")
        |> halt()
    end
  end

  defp build_key(conn, bucket, :ip) do
    ip = get_client_ip(conn)
    "#{bucket}:#{ip}"
  end

  defp build_key(conn, bucket, :album) do
    ip = get_client_ip(conn)
    album_slug = conn.path_params["slug"] || "unknown"
    "#{bucket}:#{ip}:#{album_slug}"
  end

  defp build_key(conn, bucket, :session) do
    session_id = get_session(conn, :session_id) || get_client_ip(conn)
    "#{bucket}:#{session_id}"
  end

  defp get_client_ip(conn) do
    # Check for forwarded headers first (reverse proxy)
    forwarded_for = 
      get_req_header(conn, "x-forwarded-for")
      |> List.first()

    case forwarded_for do
      nil ->
        conn.remote_ip
        |> :inet.ntoa()
        |> to_string()

      forwarded ->
        # Take the first IP (client IP) from the forwarded chain
        forwarded
        |> String.split(",")
        |> List.first()
        |> String.trim()
    end
  end
end

