defmodule PhotoShare.Media.SftpPool do
  @moduledoc """
  Connection pool for SFTP connections to Storage Box.
  Uses Poolboy to maintain a pool of persistent connections.
  """

  require Logger

  @pool_name :sftp_pool
  @default_timeout 30_000

  @doc """
  Returns the child spec for starting the pool under a supervisor.
  """
  def child_spec(_opts) do
    config = pool_config()

    poolboy_config = [
      name: {:local, @pool_name},
      worker_module: PhotoShare.Media.SftpWorker,
      size: config[:pool_size] || 5,
      max_overflow: config[:max_overflow] || 2
    ]

    :poolboy.child_spec(@pool_name, poolboy_config, [])
  end

  @doc """
  Execute a function with a pooled SFTP connection.
  The function receives {ssh_conn, sftp_channel} as argument.

  ## Example

      SftpPool.with_connection(fn {_conn, channel} ->
        :ssh_sftp.list_dir(channel, '/home')
      end)
  """
  @spec with_connection((term() -> term()), timeout()) :: term()
  def with_connection(fun, timeout \\ @default_timeout) do
    :poolboy.transaction(
      @pool_name,
      fn worker ->
        case GenServer.call(worker, :get_connection, timeout) do
          {:ok, connection} ->
            try do
              fun.(connection)
            rescue
              e ->
                Logger.error("Error in SFTP operation: #{inspect(e)}")
                # Mark connection as potentially bad
                GenServer.cast(worker, :connection_error)
                reraise e, __STACKTRACE__
            end

          {:error, reason} = error ->
            Logger.error("Failed to get SFTP connection: #{inspect(reason)}")
            error
        end
      end,
      timeout
    )
  end

  @doc """
  Check if the pool is enabled and configured.
  """
  @spec enabled?() :: boolean()
  def enabled? do
    config = pool_config()
    config[:enabled] == true and config[:host] != nil
  end

  defp pool_config do
    storage_config = Application.get_env(:photo_share, :storage, [])
    storage_box = Keyword.get(storage_config, :storage_box, [])

    [
      enabled: Keyword.get(storage_config, :mode) in [:remote, :hybrid],
      host: Keyword.get(storage_box, :host),
      pool_size: Keyword.get(storage_box, :pool_size, 5),
      max_overflow: Keyword.get(storage_box, :max_overflow, 2)
    ]
  end
end

defmodule PhotoShare.Media.SftpWorker do
  @moduledoc """
  Poolboy worker that maintains a persistent SFTP connection.
  Automatically reconnects if the connection is lost.
  """

  use GenServer
  require Logger

  @reconnect_delay 5_000

  def start_link(_args) do
    GenServer.start_link(__MODULE__, [], [])
  end

  @impl true
  def init(_) do
    # Connect lazily on first use
    {:ok, %{connection: nil, connected: false}}
  end

  @impl true
  def handle_call(:get_connection, _from, state) do
    case ensure_connected(state) do
      {:ok, connection, new_state} ->
        {:reply, {:ok, connection}, new_state}

      {:error, _reason} = error ->
        {:reply, error, %{state | connection: nil, connected: false}}
    end
  end

  @impl true
  def handle_cast(:connection_error, state) do
    # Connection had an error, close it and reconnect on next use
    cleanup_connection(state)
    {:noreply, %{state | connection: nil, connected: false}}
  end

  @impl true
  def handle_info(:reconnect, state) do
    # Attempt reconnection in background
    case connect() do
      {:ok, connection} ->
        Logger.info("SFTP reconnected successfully")
        {:noreply, %{state | connection: connection, connected: true}}

      {:error, reason} ->
        Logger.warning("SFTP reconnect failed: #{inspect(reason)}, retrying...")
        Process.send_after(self(), :reconnect, @reconnect_delay)
        {:noreply, state}
    end
  end

  @impl true
  def terminate(_reason, state) do
    cleanup_connection(state)
    :ok
  end

  # Private functions

  defp ensure_connected(%{connected: true, connection: conn} = state) when not is_nil(conn) do
    # Verify connection is still alive
    case verify_connection(conn) do
      :ok -> {:ok, conn, state}
      :error ->
        cleanup_connection(state)
        reconnect(%{state | connection: nil, connected: false})
    end
  end

  defp ensure_connected(state) do
    reconnect(state)
  end

  defp reconnect(_state) do
    case connect() do
      {:ok, connection} ->
        {:ok, connection, %{connection: connection, connected: true}}

      {:error, _reason} = error ->
        error
    end
  end

  defp connect do
    config = storage_config()

    with {:ok, conn} <- start_ssh_connection(config),
         {:ok, channel} <- start_sftp_channel(conn) do
      {:ok, {conn, channel}}
    else
      {:error, reason} ->
        Logger.error("Failed to connect to Storage Box: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp verify_connection({_conn, channel}) do
    # Try a simple operation to verify connection is alive
    case :ssh_sftp.read_file_info(channel, ~c"/") do
      {:ok, _} -> :ok
      {:error, _} -> :error
    end
  rescue
    _ -> :error
  end

  defp cleanup_connection(%{connection: nil}), do: :ok
  defp cleanup_connection(%{connection: {conn, channel}}) do
    try do
      :ssh_sftp.stop_channel(channel)
      :ssh.close(conn)
    rescue
      _ -> :ok
    end
    :ok
  end

  defp storage_config do
    Application.get_env(:photo_share, :storage, [])
    |> Keyword.get(:storage_box, [])
  end

  defp start_ssh_connection(config) do
    host = (config[:host] || "") |> to_charlist()
    port = config[:port] || 22
    user = (config[:username] || "") |> to_charlist()

    # Build base connection options
    opts = [
      user: user,
      silently_accept_hosts: true,
      user_interaction: false,
      connect_timeout: 15_000
    ]

    # Add authentication: SSH key (preferred) or password
    opts = add_auth_options(opts, config)

    case :ssh.connect(host, port, opts) do
      {:ok, conn} -> {:ok, conn}
      {:error, reason} -> {:error, {:ssh_connection_failed, reason}}
    end
  end

  defp add_auth_options(opts, config) do
    cond do
      # If password is provided, use password auth
      config[:password] && config[:password] != "" ->
        Keyword.put(opts, :password, to_charlist(config[:password]))

      # If key_path is provided, use that specific key
      config[:key_path] && config[:key_path] != "" ->
        key_path = Path.expand(config[:key_path])
        if File.exists?(key_path) do
          # Use a key callback to provide the specific key
          key_cb_opts = [key_path: key_path]
          opts
          |> Keyword.put(:key_cb, {PhotoShare.Media.SshKeyCallback, key_cb_opts})
          |> Keyword.put(:auth_methods, ~c"publickey")
        else
          Logger.warning("SSH key not found at #{key_path}, falling back to default keys")
          opts
        end

      # Default: use SSH agent or default keys (~/.ssh/id_rsa, etc.)
      true ->
        ssh_dir = Path.expand("~/.ssh")
        if File.dir?(ssh_dir) do
          Keyword.put(opts, :user_dir, to_charlist(ssh_dir))
        else
          opts
        end
    end
  end


  defp start_sftp_channel(conn) do
    case :ssh_sftp.start_channel(conn) do
      {:ok, channel} -> {:ok, channel}
      {:error, reason} ->
        :ssh.close(conn)
        {:error, {:sftp_channel_failed, reason}}
    end
  end
end

