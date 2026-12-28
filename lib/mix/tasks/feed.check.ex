defmodule Mix.Tasks.Feed.Check do
  @shortdoc "Reports each feed's health and how many long articles it offers"
  @moduledoc """
  Fetches every configured feed and prints a line for each. Saves nothing.

      mix feed.check

  "long" counts posts whose feed body is complete and long enough. When a feed
  carries only excerpts, its newest article's page is fetched to show whether
  full text can be read there.
  """
  use Mix.Task

  alias RemarkableFeed.{Extractor, Feeds}

  @requirements ["app.start"]

  @impl true
  def run(_args) do
    min_words = Application.fetch_env!(:remarkable_feed, :selection)[:min_words]

    results = Feeds.each_concurrently(Feeds.all(), &check(&1, min_words), 60_000)

    for {feed, result} <- results do
      Mix.shell().info(String.pad_trailing(feed.name, 38) <> line(result))
    end

    failed = Enum.count(results, &match?({_, {:error, _}}, &1))
    Mix.shell().info("\n#{length(results)} feeds, #{failed} failing")
  end

  defp check(feed, min_words) do
    with {:ok, items} <- Feeds.fetch(feed) do
      {excerpts, full} =
        items
        |> Enum.map(&%{url: &1.url, feed_html: &1.html})
        |> Enum.split_with(&Extractor.needs_fetch?(&1, feed.full_text))

      long = Enum.count(full, &(elem(Extractor.extract(&1), 1).word_count >= min_words))

      newest =
        items |> Enum.map(& &1.published_on) |> Enum.filter(& &1) |> Enum.max(Date, fn -> nil end)

      {:ok,
       %{
         items: length(items),
         newest: newest,
         long: long,
         excerpts: length(excerpts),
         page: page(excerpts)
       }}
    end
  end

  defp page([]), do: ""

  defp page([entry | _]) do
    case Extractor.extract(entry, :always_fetch) do
      {:ok, %{truncated: true}} -> "page: cut off"
      {:ok, result} -> "page: #{result.word_count} words"
      {:error, reason} -> "page: #{reason}"
    end
  end

  defp line({:error, reason}), do: "FAILED  #{String.slice(reason, 0, 90)}"

  defp line({:ok, r}) do
    "#{pad(r.items)} posts  newest #{r.newest || "unknown   "}  #{pad(r.long)} long  " <>
      "#{pad(r.excerpts)} short/excerpt  #{r.page}"
  end

  defp pad(number), do: String.pad_leading(to_string(number), 4)
end
