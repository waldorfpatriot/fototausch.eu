defmodule PhotoShare.Media.SshKeyCallback do
  @moduledoc """
  SSH client key callback for custom key file paths.
  Implements the :ssh_client_key_api behaviour to load keys from non-standard locations.
  """

  @behaviour :ssh_client_key_api

  require Logger

  @doc """
  Called to get user keys for authentication.
  """
  @impl true
  def user_key(algorithm, opts) do
    # Options can be passed in different formats depending on OTP version
    key_path = get_key_path(opts)

    case read_private_key(key_path, algorithm) do
      {:ok, key} ->
        Logger.debug("Returning key for algorithm #{algorithm}")
        {:ok, key}

      {:error, :algorithm_mismatch} ->
        # This is expected - the callback is called for all algorithms
        # Just return an error to tell SSH this key doesn't work for this algorithm
        {:error, :algorithm_mismatch}

      {:error, reason} ->
        Logger.debug("Failed to load key for #{algorithm}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp get_key_path(opts) when is_list(opts) do
    Logger.debug("get_key_path called with opts keys: #{inspect(Keyword.keys(opts))}")
    
    # Try different option formats - handle Erlang's double-nesting of key_cb_private
    cond do
      # OTP 25+ format: key_cb_private may contain nested key_cb_private
      Keyword.has_key?(opts, :key_cb_private) ->
        private_opts = opts[:key_cb_private]
        # Handle double nesting: key_cb_private: [key_cb_private: [key_path: ...]]
        path = cond do
          is_list(private_opts) && Keyword.has_key?(private_opts, :key_cb_private) ->
            inner = private_opts[:key_cb_private]
            if is_list(inner), do: Keyword.get(inner, :key_path), else: nil
          is_list(private_opts) ->
            Keyword.get(private_opts, :key_path)
          true ->
            nil
        end
        Logger.debug("Extracted key_path: #{inspect(path)}")
        path

      # Direct key_path in opts
      Keyword.has_key?(opts, :key_path) ->
        path = opts[:key_path]
        Logger.debug("Found key_path directly: #{inspect(path)}")
        path

      # Fallback: check if there's a user_dir we can use
      Keyword.has_key?(opts, :user_dir) ->
        # Try standard key names in user_dir
        user_dir = to_string(opts[:user_dir])
        Logger.debug("Checking user_dir: #{inspect(user_dir)}")
        cond do
          File.exists?(Path.join(user_dir, "id_ed25519")) -> Path.join(user_dir, "id_ed25519")
          File.exists?(Path.join(user_dir, "id_rsa")) -> Path.join(user_dir, "id_rsa")
          File.exists?(Path.join(user_dir, "hetzner_storage_box")) -> Path.join(user_dir, "hetzner_storage_box")
          true -> nil
        end

      true ->
        Logger.debug("No key_path found in opts: #{inspect(Keyword.keys(opts))}")
        nil
    end
  end

  defp get_key_path(_opts), do: nil

  @doc """
  Called to check if a host is trusted.
  We always return true since we use silently_accept_hosts.
  """
  @impl true
  def is_host_key(_key, _host, _port, _algorithm, _opts) do
    true
  end

  @doc """
  Called when a new host key is encountered.
  We always accept since we use silently_accept_hosts.
  """
  @impl true
  def add_host_key(_host, _port, _key, _opts) do
    :ok
  end

  # Read and decode a private key file
  defp read_private_key(path, algorithm) when is_binary(path) do
    case File.read(path) do
      {:ok, content} ->
        decode_key(content, algorithm)

      {:error, reason} ->
        {:error, {:file_read_error, reason}}
    end
  end

  defp read_private_key(_path, _algorithm) do
    {:error, :no_key_path}
  end

  defp decode_key(content, algorithm) do
    cond do
      # OpenSSH format key
      String.starts_with?(content, "-----BEGIN OPENSSH PRIVATE KEY-----") ->
        decode_openssh_key(content, algorithm)

      # Traditional PEM format
      String.contains?(content, "-----BEGIN") ->
        decode_pem_key(content, algorithm)

      true ->
        {:error, :unknown_key_format}
    end
  end

  defp decode_openssh_key(content, algorithm) do
    try do
      case :ssh_file.decode(content, :openssh_key_v1) do
        [{private_key, _attrs} | _] ->
          # Check if key matches requested algorithm
          if key_matches_algorithm?(private_key, algorithm) do
            Logger.debug("Key matches algorithm #{algorithm}")
            {:ok, private_key}
          else
            {:error, :algorithm_mismatch}
          end

        [] ->
          {:error, :empty_key}

        other ->
          Logger.debug("Unexpected openssh key decode result: #{inspect(other)}")
          {:error, :decode_failed}
      end
    rescue
      e ->
        Logger.debug("OpenSSH key decode error: #{inspect(e)}")
        {:error, {:decode_error, e}}
    end
  end

  defp decode_pem_key(content, algorithm) do
    try do
      case :public_key.pem_decode(content) do
        [entry | _] ->
          private_key = :public_key.pem_entry_decode(entry)

          if key_matches_algorithm?(private_key, algorithm) do
            Logger.debug("Key matches algorithm #{algorithm}")
            {:ok, private_key}
          else
            {:error, :algorithm_mismatch}
          end

        [] ->
          {:error, :empty_pem}
      end
    rescue
      e ->
        Logger.debug("PEM key decode error: #{inspect(e)}")
        {:error, {:decode_error, e}}
    end
  end

  # Check if a decoded key matches the requested SSH algorithm
  defp key_matches_algorithm?(key, algorithm) do
    case {key, algorithm} do
      # Ed25519 keys - OID {1, 3, 101, 112} is Ed25519
      {{:ECPrivateKey, _, _, {:namedCurve, {1, 3, 101, 112}}, _, _}, :"ssh-ed25519"} -> true

      # Ed25519 in ed_pri tuple format from ssh_file.decode
      {{:ed_pri, :ed25519, _, _}, :"ssh-ed25519"} -> true

      # RSA keys
      {{:RSAPrivateKey, _, _, _, _, _, _, _, _, _, _}, :"rsa-sha2-256"} -> true
      {{:RSAPrivateKey, _, _, _, _, _, _, _, _, _, _}, :"rsa-sha2-512"} -> true
      {{:RSAPrivateKey, _, _, _, _, _, _, _, _, _, _}, :"ssh-rsa"} -> true

      # ECDSA NIST P-256 keys - OID {1, 2, 840, 10045, 3, 1, 7}
      {{:ECPrivateKey, _, _, {:namedCurve, {1, 2, 840, 10045, 3, 1, 7}}, _, _}, :"ecdsa-sha2-nistp256"} -> true

      # ECDSA NIST P-384 keys - OID {1, 3, 132, 0, 34}
      {{:ECPrivateKey, _, _, {:namedCurve, {1, 3, 132, 0, 34}}, _, _}, :"ecdsa-sha2-nistp384"} -> true

      # ECDSA NIST P-521 keys - OID {1, 3, 132, 0, 35}
      {{:ECPrivateKey, _, _, {:namedCurve, {1, 3, 132, 0, 35}}, _, _}, :"ecdsa-sha2-nistp521"} -> true

      # DSA keys
      {{:DSAPrivateKey, _, _, _, _, _}, :"ssh-dss"} -> true

      # Ed448 keys - OID {1, 3, 101, 113}
      {{:ECPrivateKey, _, _, {:namedCurve, {1, 3, 101, 113}}, _, _}, :"ssh-ed448"} -> true

      # No match - key doesn't support this algorithm
      _ ->
        Logger.debug("Algorithm mismatch: key type #{inspect(elem(key, 0))}, requested #{algorithm}")
        false
    end
  end
end

