defmodule PhotoShareWeb.Plugs.SecurityHeaders do
  @moduledoc """
  Plug to add security headers to all responses.
  
  Headers added:
  - Content-Security-Policy: Restricts resource loading
  - X-Content-Type-Options: Prevents MIME sniffing
  - X-Frame-Options: Prevents clickjacking
  - X-XSS-Protection: Legacy XSS protection
  - Referrer-Policy: Controls referrer information
  - Permissions-Policy: Restricts browser features
  """

  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    conn
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_header("x-frame-options", "SAMEORIGIN")
    |> put_resp_header("x-xss-protection", "1; mode=block")
    |> put_resp_header("referrer-policy", "strict-origin-when-cross-origin")
    |> put_resp_header("permissions-policy", "camera=(), microphone=(), geolocation=()")
    |> put_content_security_policy()
  end

  defp put_content_security_policy(conn) do
    # CSP that allows our app to work while being secure
    csp = [
      "default-src 'self'",
      "script-src 'self' 'unsafe-inline'",  # Required for LiveView
      "style-src 'self' 'unsafe-inline'",   # Required for Tailwind
      "img-src 'self' data: blob:",         # Allow image previews
      "font-src 'self'",
      "connect-src 'self' wss: ws: https://fcm.googleapis.com",  # WebSocket + FCM for push
      "worker-src 'self'",                  # Allow service workers
      "frame-ancestors 'self'",
      "base-uri 'self'",
      "form-action 'self'"
    ]
    |> Enum.join("; ")

    put_resp_header(conn, "content-security-policy", csp)
  end
end

