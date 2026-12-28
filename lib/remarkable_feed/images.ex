defmodule RemarkableFeed.Images do
  @moduledoc "Downloads article images and prepares them for the e-ink screen."

  require Logger
  alias RemarkableFeed.{Html, Http}
  alias Vix.Vips.{Image, Operation}

  # The text column's width in screen pixels: 307 of 447 pt on a 1404 px screen.
  @max_width 964
  # Taller than this is never shown, because a picture is at most 400 pt high.
  @max_height 1_256
  # Smaller pictures are icons, emoji and tracking pixels.
  @min_size 40
  @max_per_article 40

  @type picture :: %{key: String.t(), data: binary, width: integer, height: integer}

  @doc "Fetches the images in `tree`. Returns `%{url => picture}`; failures are left out."
  @spec fetch_all(list) :: %{String.t() => picture}
  def fetch_all(tree) do
    tree
    |> Html.find(["img"])
    |> Enum.map(&Html.attr(&1, "src"))
    |> Enum.uniq()
    |> Enum.take(@max_per_article)
    |> Task.async_stream(&{&1, fetch(&1)},
      max_concurrency: 6,
      timeout: 40_000,
      on_timeout: :kill_task
    )
    |> Enum.flat_map(fn
      {:ok, {url, {:ok, picture}}} ->
        [{url, picture}]

      {:ok, {_, {:error, "too small"}}} ->
        []

      {:ok, {url, {:error, reason}}} ->
        Logger.warning("image left out, #{String.slice(reason, 0, 120)}: #{url}")
        []

      {:exit, _} ->
        Logger.warning("image left out, timed out")
        []
    end)
    |> Map.new()
  end

  defp fetch(url) do
    with {:ok, response} <- Http.get(url),
         {:ok, picture} <- prepare(response.body),
         :ok <- check(picture) do
      key = Base.encode16(:crypto.hash(:sha256, picture.data), case: :lower)
      {:ok, Map.put(picture, :key, key)}
    end
  rescue
    error -> {:error, Exception.message(error)}
  end

  @doc "Shrinks to the screen, flattens transparency onto white, converts to greyscale JPEG."
  def prepare(data) do
    with {:ok, original} <- Image.new_from_buffer(data),
         {width, height} = {Image.width(original), Image.height(original)},
         true <- width >= @min_size and height >= @min_size,
         {:ok, image} <-
           Operation.thumbnail_buffer(data, @max_width,
             height: @max_height,
             size: :VIPS_SIZE_DOWN
           ),
         {:ok, image} <- flatten(image),
         {:ok, image} <- Operation.colourspace(image, :VIPS_INTERPRETATION_B_W),
         {:ok, jpeg} <- Operation.jpegsave_buffer(image, Q: 80) do
      {:ok, %{data: jpeg, width: width, height: height}}
    else
      false -> {:error, "too small"}
      {:error, reason} -> {:error, inspect(reason)}
    end
  end

  defp flatten(image) do
    if Image.has_alpha?(image),
      do: Operation.flatten(image, background: [255.0]),
      else: {:ok, image}
  end

  # One image Typst can't read would fail the whole issue, so try it alone.
  defp check(%{data: data}) do
    source = ~s|#image(read("x", encoding: none))|

    case Typst.render_to_pdf(source, [], eex: false, assets: [{"x", data}]) do
      {:ok, _} -> :ok
      error -> error
    end
  end
end
