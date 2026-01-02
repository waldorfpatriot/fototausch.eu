defmodule PhotoShare.Release do
  @moduledoc """
  Release tasks that can be run via `bin/photo_share eval`.

  Usage:
    bin/photo_share eval "PhotoShare.Release.migrate()"
  """

  @app :photo_share

  @doc """
  Run all pending database migrations.
  """
  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  @doc """
  Rollback the last migration.
  """
  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  @doc """
  Create the database (if it doesn't exist).
  """
  def create do
    load_app()

    for repo <- repos() do
      case repo.__adapter__.storage_up(repo.config) do
        :ok -> IO.puts("Database created")
        {:error, :already_up} -> IO.puts("Database already exists")
        {:error, term} -> raise "Failed to create database: #{inspect(term)}"
      end
    end
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    Application.load(@app)
    Application.ensure_all_started(:ssl)
  end
end

