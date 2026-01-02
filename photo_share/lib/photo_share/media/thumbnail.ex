defmodule PhotoShare.Media.Thumbnail do
  @moduledoc """
  Handles thumbnail generation using the Image library (libvips wrapper).
  """

  @thumbnail_width 400
  @thumbnail_height 400
  @preview_max_dimension 1920

  @type dimensions :: %{width: non_neg_integer(), height: non_neg_integer()}
  @type exif_data :: %{taken_at: DateTime.t() | nil}

  @doc """
  Generates a thumbnail for an image file.
  Returns {:ok, binary} or {:error, reason}
  """
  @spec generate(String.t()) :: {:ok, binary()} | {:error, term()}
  def generate(source_path) do
    with {:ok, image} <- Image.open(source_path),
         {:ok, thumbnail} <- Image.thumbnail(image, @thumbnail_width, height: @thumbnail_height, crop: :attention),
         {:ok, binary} <- Image.write(thumbnail, :memory, suffix: ".webp", quality: 80) do
      {:ok, binary}
    end
  end

  @doc """
  Generates a web-optimized preview image for lightbox viewing.
  Resizes to max 1920px on the longest dimension while preserving aspect ratio.
  Returns {:ok, binary} or {:error, reason}
  """
  @spec generate_preview(String.t()) :: {:ok, binary()} | {:error, term()}
  def generate_preview(source_path) do
    with {:ok, image} <- Image.open(source_path),
         {:ok, preview} <- resize_to_max_dimension(image, @preview_max_dimension),
         {:ok, binary} <- Image.write(preview, :memory, suffix: ".webp", quality: 85) do
      {:ok, binary}
    end
  end

  @spec resize_to_max_dimension(Vix.Vips.Image.t(), non_neg_integer()) ::
          {:ok, Vix.Vips.Image.t()} | {:error, term()}
  defp resize_to_max_dimension(image, max_dim) do
    width = Image.width(image)
    height = Image.height(image)

    # If image is already smaller than max dimension, return as-is
    if width <= max_dim and height <= max_dim do
      {:ok, image}
    else
      # Scale down to fit within max_dim, preserving aspect ratio
      if width >= height do
        Image.thumbnail(image, max_dim)
      else
        Image.thumbnail(image, max_dim, height: max_dim)
      end
    end
  end

  @doc """
  Extracts image dimensions from a file.
  Returns {:ok, %{width: w, height: h}} or {:error, reason}
  """
  @spec get_dimensions(String.t()) :: {:ok, dimensions()} | {:error, term()}
  def get_dimensions(source_path) do
    with {:ok, image} <- Image.open(source_path) do
      {:ok, %{width: Image.width(image), height: Image.height(image)}}
    end
  end

  @doc """
  Extracts EXIF data from an image.
  Returns {:ok, %{taken_at: datetime}} or {:ok, %{taken_at: nil}} if no EXIF data.
  """
  @spec get_exif_data(String.t()) :: {:ok, exif_data()}
  def get_exif_data(source_path) do
    case Image.open(source_path) do
      {:ok, image} ->
        {:ok, extract_exif(image)}

      {:error, _reason} ->
        {:ok, %{taken_at: nil}}
    end
  end

  @spec extract_exif(Vix.Vips.Image.t()) :: exif_data()
  defp extract_exif(image) do
    taken_at =
      case Image.exif(image) do
        # JPEG returns {:ok, map}
        {:ok, exif} when is_map(exif) ->
          parse_exif_date(exif["DateTimeOriginal"] || exif["DateTime"])

        # PNG returns raw binary with embedded EXIF data
        binary when is_binary(binary) ->
          extract_date_from_binary(binary)

        _ ->
          nil
      end

    %{taken_at: taken_at}
  end

  # Extract date strings from raw EXIF binary (for PNG files)
  @spec extract_date_from_binary(binary()) :: DateTime.t() | nil
  defp extract_date_from_binary(binary) do
    # EXIF dates are stored as "YYYY:MM:DD HH:MM:SS" strings
    case Regex.run(~r/\d{4}:\d{2}:\d{2} \d{2}:\d{2}:\d{2}/, binary) do
      [date_string | _] -> parse_exif_date(date_string)
      _ -> nil
    end
  end

  @spec parse_exif_date(String.t() | nil) :: DateTime.t() | nil
  defp parse_exif_date(nil), do: nil

  defp parse_exif_date(date_string) when is_binary(date_string) do
    # EXIF dates are typically in format "2024:01:15 14:30:00"
    with [_, year, month, day, hour, min, sec] <-
           Regex.run(~r/(\d{4}):(\d{2}):(\d{2}) (\d{2}):(\d{2}):(\d{2})/, date_string),
         {:ok, naive} <-
           NaiveDateTime.new(
             String.to_integer(year),
             String.to_integer(month),
             String.to_integer(day),
             String.to_integer(hour),
             String.to_integer(min),
             String.to_integer(sec)
           ) do
      DateTime.from_naive!(naive, "Etc/UTC")
    else
      _ -> nil
    end
  end

  defp parse_exif_date(_), do: nil
end
