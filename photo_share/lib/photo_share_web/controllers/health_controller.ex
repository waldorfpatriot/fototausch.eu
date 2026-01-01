defmodule PhotoShareWeb.HealthController do
  @moduledoc """
  Health check endpoint for load balancers and monitoring.
  """

  use PhotoShareWeb, :controller

  alias PhotoShare.Repo

  @doc """
  Returns health status of the application.
  
  Checks:
  - Database connectivity
  - Application running
  
  Returns 200 OK if healthy, 503 Service Unavailable if not.
  """
  def check(conn, _params) do
    case check_database() do
      :ok ->
        conn
        |> put_status(:ok)
        |> json(%{
          status: "healthy",
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601(),
          checks: %{
            database: "ok"
          }
        })

      {:error, reason} ->
        conn
        |> put_status(:service_unavailable)
        |> json(%{
          status: "unhealthy",
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601(),
          checks: %{
            database: "error: #{reason}"
          }
        })
    end
  end

  defp check_database do
    try do
      Repo.query!("SELECT 1")
      :ok
    rescue
      e -> {:error, Exception.message(e)}
    end
  end
end

