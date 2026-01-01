defmodule PhotoShareWeb.ErrorHTML do
  @moduledoc """
  This module is invoked by your endpoint in case of errors on HTML requests.
  """
  use PhotoShareWeb, :html

  def render("403.html", assigns) do
    message = Map.get(assigns, :message, "You don't have permission to access this resource")
    
    """
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Access Denied</title>
      <style>
        body {
          font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
          background: linear-gradient(135deg, #0f172a 0%, #1e1b4b 50%, #0f172a 100%);
          min-height: 100vh;
          display: flex;
          align-items: center;
          justify-content: center;
          margin: 0;
          color: white;
        }
        .container {
          text-align: center;
          padding: 2rem;
        }
        .icon {
          width: 80px;
          height: 80px;
          background: linear-gradient(135deg, #ef4444, #f97316);
          border-radius: 20px;
          display: flex;
          align-items: center;
          justify-content: center;
          margin: 0 auto 1.5rem;
          font-size: 2.5rem;
        }
        h1 {
          font-size: 1.5rem;
          margin-bottom: 0.5rem;
        }
        p {
          color: #94a3b8;
          margin-bottom: 1.5rem;
        }
        a {
          display: inline-block;
          padding: 0.75rem 1.5rem;
          background: rgba(255,255,255,0.1);
          color: white;
          text-decoration: none;
          border-radius: 12px;
          transition: background 0.2s;
        }
        a:hover {
          background: rgba(255,255,255,0.2);
        }
      </style>
    </head>
    <body>
      <div class="container">
        <div class="icon">🔒</div>
        <h1>Access Denied</h1>
        <p>#{message}</p>
        <a href="/">← Back to home</a>
      </div>
    </body>
    </html>
    """
  end

  def render("404.html", _assigns) do
    """
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Not Found</title>
      <style>
        body {
          font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
          background: linear-gradient(135deg, #0f172a 0%, #1e1b4b 50%, #0f172a 100%);
          min-height: 100vh;
          display: flex;
          align-items: center;
          justify-content: center;
          margin: 0;
          color: white;
        }
        .container {
          text-align: center;
          padding: 2rem;
        }
        .icon {
          width: 80px;
          height: 80px;
          background: linear-gradient(135deg, #8b5cf6, #d946ef);
          border-radius: 20px;
          display: flex;
          align-items: center;
          justify-content: center;
          margin: 0 auto 1.5rem;
          font-size: 2.5rem;
        }
        h1 {
          font-size: 1.5rem;
          margin-bottom: 0.5rem;
        }
        p {
          color: #94a3b8;
          margin-bottom: 1.5rem;
        }
        a {
          display: inline-block;
          padding: 0.75rem 1.5rem;
          background: rgba(255,255,255,0.1);
          color: white;
          text-decoration: none;
          border-radius: 12px;
          transition: background 0.2s;
        }
        a:hover {
          background: rgba(255,255,255,0.2);
        }
      </style>
    </head>
    <body>
      <div class="container">
        <div class="icon">🔍</div>
        <h1>Page Not Found</h1>
        <p>The page you're looking for doesn't exist.</p>
        <a href="/">← Back to home</a>
      </div>
    </body>
    </html>
    """
  end

  def render("500.html", _assigns) do
    """
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Server Error</title>
      <style>
        body {
          font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
          background: linear-gradient(135deg, #0f172a 0%, #1e1b4b 50%, #0f172a 100%);
          min-height: 100vh;
          display: flex;
          align-items: center;
          justify-content: center;
          margin: 0;
          color: white;
        }
        .container {
          text-align: center;
          padding: 2rem;
        }
        .icon {
          width: 80px;
          height: 80px;
          background: linear-gradient(135deg, #ef4444, #f97316);
          border-radius: 20px;
          display: flex;
          align-items: center;
          justify-content: center;
          margin: 0 auto 1.5rem;
          font-size: 2.5rem;
        }
        h1 {
          font-size: 1.5rem;
          margin-bottom: 0.5rem;
        }
        p {
          color: #94a3b8;
          margin-bottom: 1.5rem;
        }
        a {
          display: inline-block;
          padding: 0.75rem 1.5rem;
          background: rgba(255,255,255,0.1);
          color: white;
          text-decoration: none;
          border-radius: 12px;
          transition: background 0.2s;
        }
        a:hover {
          background: rgba(255,255,255,0.2);
        }
      </style>
    </head>
    <body>
      <div class="container">
        <div class="icon">⚠️</div>
        <h1>Something Went Wrong</h1>
        <p>We're working on fixing this. Please try again later.</p>
        <a href="/">← Back to home</a>
      </div>
    </body>
    </html>
    """
  end

  # Fallback for other error codes
  def render(template, _assigns) do
    Phoenix.Controller.status_message_from_template(template)
  end
end
