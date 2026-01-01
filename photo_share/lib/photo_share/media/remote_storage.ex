defmodule PhotoShare.Media.RemoteStorage do
  @moduledoc """
  SFTP client for Hetzner Storage Box using Erlang's :ssh module.
  Follows Elixir patterns: with expressions, tagged tuples, proper cleanup.
  """

  require Logger

  @type connection :: {pid(), pid()}  # {ssh_conn, sftp_channel}
  @type path :: String.t()

  @doc """
  Connects to the Storage Box via SFTP.
  Returns {:ok, {ssh_conn, sftp_channel}} or {:error, reason}.
  """
  @spec connect() :: {:ok, connection()} | {:error, term()}
  def connect do
    config = storage_config()
    
    # Use ssh_sftp.start_channel/3 directly with host/port - it handles both
    # SSH connection and SFTP channel creation in one step
    host = to_charlist(config[:host])
    port = config[:port] || 23
    opts = build_sftp_options(config)
    
    Logger.debug("Connecting to SFTP: #{host}:#{port}")
    
    case :ssh_sftp.start_channel(host, port, opts) do
      {:ok, channel, conn} ->
        Logger.debug("SFTP connection established successfully")
        {:ok, {conn, channel}}
      {:error, reason} ->
        Logger.error("Failed to connect to Storage Box: #{inspect(reason)}")
        {:error, {:sftp_connection_failed, reason}}
    end
  end
  
  defp build_sftp_options(config) do
    user = to_charlist(config[:username] || config[:user])
    key_path = config[:key_path] |> Path.expand()
    
    # Pass key_path directly to our callback module (Erlang wraps it in key_cb_private)
    base_opts = [
      user: user,
      silently_accept_hosts: true,
      user_interaction: false,
      auth_methods: ~c"publickey",
      key_cb: {PhotoShare.Media.SshKeyCallback, [key_path: key_path]},
      connect_timeout: 15_000
    ]
    
    # Add user_dir if key exists
    if key_path && File.exists?(key_path) do
      Keyword.put(base_opts, :user_dir, to_charlist(Path.dirname(key_path)))
    else
      base_opts
    end
  end

  @doc """
  Disconnects from the Storage Box.
  """
  @spec disconnect(connection()) :: :ok
  def disconnect({conn, channel}) do
    :ssh_sftp.stop_channel(channel)
    :ssh.close(conn)
    :ok
  end

  @doc """
  Upload a file to the Storage Box.
  """
  @spec upload(path(), path()) :: :ok | {:error, term()}
  def upload(local_path, remote_path) do
    with {:ok, {conn, channel}} <- connect(),
         {:ok, content} <- File.read(local_path),
         :ok <- ensure_remote_dir(channel, remote_path),
         :ok <- write_remote_file(channel, remote_path, content) do
      disconnect({conn, channel})
      :ok
    else
      {:error, reason} = error ->
        Logger.error("Upload failed for #{local_path} -> #{remote_path}: #{inspect(reason)}")
        error
    end
  end

  @doc """
  Upload binary content directly to the Storage Box.
  """
  @spec upload_binary(binary(), path()) :: :ok | {:error, term()}
  def upload_binary(content, remote_path) when is_binary(content) do
    with {:ok, {conn, channel}} <- connect(),
         :ok <- ensure_remote_dir(channel, remote_path),
         :ok <- write_remote_file(channel, remote_path, content) do
      disconnect({conn, channel})
      :ok
    else
      {:error, reason} = error ->
        Logger.error("Upload binary failed for #{remote_path}: #{inspect(reason)}")
        error
    end
  end

  @doc """
  Download a file from the Storage Box.
  """
  @spec download(path(), path()) :: :ok | {:error, term()}
  def download(remote_path, local_path) do
    with {:ok, {conn, channel}} <- connect(),
         {:ok, content} <- read_remote_file(channel, remote_path),
         :ok <- File.mkdir_p(Path.dirname(local_path)),
         :ok <- File.write(local_path, content) do
      disconnect({conn, channel})
      :ok
    else
      {:error, reason} = error ->
        Logger.error("Download failed for #{remote_path} -> #{local_path}: #{inspect(reason)}")
        error
    end
  end

  @doc """
  Read a file from the Storage Box into memory.
  """
  @spec read(path()) :: {:ok, binary()} | {:error, term()}
  def read(remote_path) do
    with {:ok, {conn, channel}} <- connect(),
         {:ok, content} <- read_remote_file(channel, remote_path) do
      disconnect({conn, channel})
      {:ok, content}
    else
      {:error, reason} = error ->
        Logger.error("Read failed for #{remote_path}: #{inspect(reason)}")
        error
    end
  end

  @doc """
  Check if a file exists on the Storage Box.
  """
  @spec exists?(path()) :: boolean()
  def exists?(remote_path) do
    case connect() do
      {:ok, {conn, channel}} ->
        result = case :ssh_sftp.read_file_info(channel, to_charlist(remote_path)) do
          {:ok, _info} -> true
          {:error, _} -> false
        end
        disconnect({conn, channel})
        result

      {:error, _} ->
        false
    end
  end

  @doc """
  Delete a file from the Storage Box.
  """
  @spec delete(path()) :: :ok | {:error, term()}
  def delete(remote_path) do
    with {:ok, {conn, channel}} <- connect(),
         :ok <- delete_remote_file(channel, remote_path) do
      disconnect({conn, channel})
      :ok
    else
      {:error, reason} = error ->
        Logger.error("Delete failed for #{remote_path}: #{inspect(reason)}")
        error
    end
  end

  @doc """
  Delete a directory and all its contents recursively.
  """
  @spec delete_dir(path()) :: :ok | {:error, term()}
  def delete_dir(remote_path) do
    with {:ok, {conn, channel}} <- connect(),
         :ok <- delete_dir_recursive(channel, remote_path) do
      disconnect({conn, channel})
      :ok
    else
      {:error, reason} = error ->
        Logger.error("Delete dir failed for #{remote_path}: #{inspect(reason)}")
        error
    end
  end

  @doc """
  Create a directory with all parent directories.
  """
  @spec mkdir_p(path()) :: :ok | {:error, term()}
  def mkdir_p(remote_path) do
    with {:ok, {conn, channel}} <- connect() do
      result = create_directories(channel, remote_path)
      disconnect({conn, channel})
      result
    end
  end

  @doc """
  List files in a directory.
  """
  @spec list_dir(path()) :: {:ok, [String.t()]} | {:error, term()}
  def list_dir(remote_path) do
    with {:ok, {conn, channel}} <- connect(),
         {:ok, files} <- list_remote_dir(channel, remote_path) do
      disconnect({conn, channel})
      {:ok, files}
    else
      {:error, reason} = error ->
        Logger.error("List dir failed for #{remote_path}: #{inspect(reason)}")
        error
    end
  end

  @doc """
  Test the connection to the Storage Box.
  Returns {:ok, :connected} if connection works, {:error, reason} otherwise.
  """
  @spec check_connection() :: {:ok, :connected} | {:error, term()}
  def check_connection do
    Logger.debug("Starting connection check to Storage Box")
    case connect() do
      {:ok, {conn, channel}} ->
        Logger.debug("SSH connection established, testing SFTP...")
        # Try to make and remove a test directory to verify SFTP works
        test_dir = ~c".connection_test_#{:erlang.system_time(:millisecond)}"
        Logger.debug("Testing SFTP with mkdir: #{test_dir}")
        result = case :ssh_sftp.make_dir(channel, test_dir, 15_000) do
          :ok ->
            Logger.info("Storage Box connection successful!")
            # Clean up test directory
            :ssh_sftp.del_dir(channel, test_dir, 5_000)
            {:ok, :connected}
          {:error, :timeout} ->
            Logger.error("SFTP timeout - Storage Box may be slow or unresponsive")
            {:error, {:sftp_error, :timeout}}
          {:error, reason} ->
            # Permission error or existing dir still means SFTP works
            Logger.info("Storage Box connection working (mkdir returned #{inspect(reason)})")
            {:ok, :connected}
        end
        disconnect({conn, channel})
        result

      {:error, reason} ->
        Logger.error("Connection check failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Returns the base path on the Storage Box.
  """
  @spec base_path() :: path()
  def base_path do
    storage_config()[:base_path] || "/home"
  end

  @doc """
  Returns the remote path for an album.
  """
  @spec album_path(integer()) :: path()
  def album_path(album_id) do
    Path.join([base_path(), "albums", "#{album_id}"])
  end

  @doc """
  Returns the remote path for an album's originals.
  """
  @spec originals_path(integer()) :: path()
  def originals_path(album_id) do
    Path.join(album_path(album_id), "originals")
  end

  @doc """
  Returns the remote path for an album's thumbnails.
  """
  @spec thumbnails_path(integer()) :: path()
  def thumbnails_path(album_id) do
    Path.join(album_path(album_id), "thumbnails")
  end

  @doc """
  Returns the full remote path for an original photo.
  """
  @spec original_remote_path(integer(), String.t(), String.t()) :: path()
  def original_remote_path(album_id, uuid, extension) do
    Path.join(originals_path(album_id), "#{uuid}.#{extension}")
  end

  @doc """
  Returns the full remote path for a thumbnail.
  """
  @spec thumbnail_remote_path(integer(), String.t()) :: path()
  def thumbnail_remote_path(album_id, uuid) do
    Path.join(thumbnails_path(album_id), "#{uuid}_thumb.webp")
  end

  # ============================================================================
  # Private Functions
  # ============================================================================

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
    Logger.debug("Starting SFTP channel...")
    case :ssh_sftp.start_channel(conn, timeout: 10_000) do
      {:ok, channel} ->
        Logger.debug("SFTP channel started successfully")
        {:ok, channel}
      {:error, reason} ->
        Logger.error("Failed to start SFTP channel: #{inspect(reason)}")
        :ssh.close(conn)
        {:error, {:sftp_channel_failed, reason}}
    end
  end

  defp ensure_remote_dir(channel, remote_path) do
    remote_dir = Path.dirname(remote_path)
    create_directories(channel, remote_dir)
  end

  defp create_directories(channel, path) do
    path
    |> Path.split()
    |> Enum.reduce("", fn part, acc ->
      current = if acc == "", do: "/#{part}", else: Path.join(acc, part)
      # Ignore errors - directory might already exist
      :ssh_sftp.make_dir(channel, to_charlist(current))
      current
    end)

    :ok
  end

  defp write_remote_file(channel, remote_path, content) do
    case :ssh_sftp.write_file(channel, to_charlist(remote_path), content) do
      :ok -> :ok
      {:error, reason} -> {:error, {:write_failed, reason}}
    end
  end

  defp read_remote_file(channel, remote_path) do
    case :ssh_sftp.read_file(channel, to_charlist(remote_path)) do
      {:ok, content} -> {:ok, content}
      {:error, reason} -> {:error, {:read_failed, reason}}
    end
  end

  defp delete_remote_file(channel, remote_path) do
    case :ssh_sftp.delete(channel, to_charlist(remote_path)) do
      :ok -> :ok
      {:error, :no_such_file} -> :ok  # Already gone, that's fine
      {:error, reason} -> {:error, {:delete_failed, reason}}
    end
  end

  defp list_remote_dir(channel, remote_path) do
    case :ssh_sftp.list_dir(channel, to_charlist(remote_path)) do
      {:ok, files} ->
        # Filter out . and .. and convert to strings
        filtered = files
                   |> Enum.map(&to_string/1)
                   |> Enum.reject(&(&1 in [".", ".."]))
        {:ok, filtered}
      {:error, reason} ->
        {:error, {:list_failed, reason}}
    end
  end

  defp delete_dir_recursive(channel, remote_path) do
    case :ssh_sftp.list_dir(channel, to_charlist(remote_path)) do
      {:ok, files} ->
        # Delete all files and subdirectories
        files
        |> Enum.map(&to_string/1)
        |> Enum.reject(&(&1 in [".", ".."]))
        |> Enum.each(fn file ->
          full_path = Path.join(remote_path, file)
          case :ssh_sftp.read_file_info(channel, to_charlist(full_path)) do
            {:ok, {:file_info, _, :directory, _, _, _, _, _, _, _, _, _, _, _}} ->
              delete_dir_recursive(channel, full_path)
            {:ok, _} ->
              :ssh_sftp.delete(channel, to_charlist(full_path))
            {:error, _} ->
              :ok
          end
        end)

        # Now delete the empty directory
        :ssh_sftp.del_dir(channel, to_charlist(remote_path))
        :ok

      {:error, :no_such_file} ->
        # Directory doesn't exist, that's fine
        :ok

      {:error, reason} ->
        {:error, {:delete_dir_failed, reason}}
    end
  end
end

