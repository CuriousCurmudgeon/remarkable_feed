defmodule RemarkableFeed.Feeds do
  @moduledoc "The configured feeds, and fetching them."

  require Logger
  alias RemarkableFeed.{FeedParser, Http, Store}

  def all, do: Application.fetch_env!(:remarkable_feed, :feeds)

  @doc "Fetches one feed and parses it."
  def fetch(feed) do
    with {:ok, response} <- Http.get(feed.url) do
      response |> Http.text() |> FeedParser.parse(feed.url)
    end
  rescue
    error -> {:error, Exception.message(error)}
  end

  @doc "Runs `fun` on each feed, 8 at a time. Returns `[{feed, result}]`; a timeout is an error."
  def each_concurrently(feeds, fun, timeout \\ 40_000) do
    feeds
    |> Task.async_stream(fun, max_concurrency: 8, timeout: timeout, on_timeout: :kill_task)
    |> Enum.zip_with(feeds, fn
      {:ok, result}, feed -> {feed, result}
      {:exit, _}, feed -> {feed, {:error, "timed out"}}
    end)
  end

  @doc "Fetches every feed and saves new entries. Failing feeds are logged and skipped."
  def refresh(feeds \\ all()) do
    for {feed, result} <- each_concurrently(feeds, &fetch/1) do
      case result do
        {:ok, items} ->
          new = Store.save_items(feed.name, items)
          if new > 0, do: Logger.info("#{feed.name}: #{new} new")

        {:error, reason} ->
          Logger.warning("#{feed.name}: skipped, #{reason}")
      end
    end

    :ok
  end
end
