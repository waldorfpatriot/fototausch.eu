defmodule PhotoShare.Media.ContentType do
  @moduledoc """
  Handles content type detection and file extension mapping for media files.
  """

  @type extension :: String.t()
  @type mime_type :: String.t()

  @allowed_types ~w(image/jpeg image/png image/gif image/webp image/heic image/heif)

  @extension_map %{
    "image/jpeg" => "jpg",
    "image/png" => "png",
    "image/gif" => "gif",
    "image/webp" => "webp",
    "image/heic" => "heic",
    "image/heif" => "heif"
  }

  @doc """
  Returns the list of allowed MIME types for uploads.
  """
  @spec allowed_types() :: [mime_type()]
  def allowed_types, do: @allowed_types

  @doc """
  Returns true if the content type is allowed.
  """
  @spec allowed?(mime_type()) :: boolean()
  def allowed?(content_type), do: content_type in @allowed_types

  @doc """
  Returns the file extension for a given MIME type.
  Defaults to "jpg" for unknown types.

  ## Examples

      iex> PhotoShare.Media.ContentType.extension("image/png")
      "png"

      iex> PhotoShare.Media.ContentType.extension("unknown/type")
      "jpg"
  """
  @spec extension(mime_type()) :: extension()
  def extension(content_type) do
    Map.get(@extension_map, content_type, "jpg")
  end

  @doc """
  Returns the MIME type for a given file extension.
  Returns nil if the extension is not recognized.

  ## Examples

      iex> PhotoShare.Media.ContentType.mime_type("png")
      "image/png"

      iex> PhotoShare.Media.ContentType.mime_type("unknown")
      nil
  """
  @spec mime_type(extension()) :: mime_type() | nil
  def mime_type(ext) do
    @extension_map
    |> Enum.find(fn {_mime, extension} -> extension == ext end)
    |> case do
      {mime, _ext} -> mime
      nil -> nil
    end
  end
end


