defmodule PhotoShare.Repo do
  use Ecto.Repo,
    otp_app: :photo_share,
    adapter: Ecto.Adapters.Postgres
end
