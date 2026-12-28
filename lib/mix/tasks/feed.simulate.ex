defmodule Mix.Tasks.Feed.Simulate do
  @shortdoc "Shows which articles the coming days would bring"
  @moduledoc """
  Plays the selection forward from today over the entries already stored.

      mix feed.simulate
      mix feed.simulate --days 60

  No new posts arrive during the simulation, so it leans on the backlog more
  than real days will. Article pages are fetched and cached as needed.
  """
  use Mix.Task

  alias RemarkableFeed.Builder

  @requirements ["app.start"]

  @impl true
  def run(args) do
    {opts, _} = OptionParser.parse!(args, strict: [days: :integer])
    today = NaiveDateTime.to_date(NaiveDateTime.local_now())
    issues = Builder.simulate(today, Keyword.get(opts, :days, 30))

    for {date, entries} <- issues do
      Mix.shell().info("#{date}  #{entries |> Enum.map(& &1.word_count) |> Enum.sum()} words")

      for entry <- entries do
        Mix.shell().info(
          "    #{entry.published_on || "undated   "}  #{entry.feed}: #{entry.title} (#{entry.word_count})"
        )
      end
    end

    entries = Enum.flat_map(issues, &elem(&1, 1))
    Mix.shell().info("\n#{length(entries)} articles in #{length(issues)} days")

    for {feed, count} <-
          entries |> Enum.frequencies_by(& &1.feed) |> Enum.sort_by(&(-elem(&1, 1))) do
      Mix.shell().info("#{String.pad_leading(to_string(count), 4)}  #{feed}")
    end
  end
end
