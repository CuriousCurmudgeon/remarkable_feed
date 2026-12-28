defmodule Mix.Tasks.Feed.Build do
  @shortdoc "Builds a sample issue without sending it"
  @moduledoc """
  Fetches the feeds and writes the PDF that would be sent, without uploading it
  or marking its articles as used.

      mix feed.build --dry-run
      mix feed.build --dry-run --date 2027-01-05 --no-fetch

  `--no-fetch` works from the entries already stored. To send an issue, use
  `mix feed.daily`.
  """
  use Mix.Task

  alias RemarkableFeed.{Builder, Feeds}

  @requirements ["app.start"]

  @impl true
  def run(args) do
    {opts, _} =
      OptionParser.parse!(args, strict: [dry_run: :boolean, date: :string, fetch: :boolean])

    if !opts[:dry_run],
      do: Mix.raise("only --dry-run is supported; mix feed.daily sends an issue")

    date =
      if opts[:date],
        do: Date.from_iso8601!(opts[:date]),
        else: NaiveDateTime.to_date(NaiveDateTime.local_now())

    if Keyword.get(opts, :fetch, true), do: Feeds.refresh()

    case Builder.build(date, "draft-#{date}.pdf") do
      {:ok, path, entries} ->
        for entry <- entries do
          Mix.shell().info("#{entry.feed}: #{entry.title} (#{entry.word_count} words)")
        end

        Mix.shell().info("#{path} (#{div(File.stat!(path).size, 1024)} KB)")

      :empty ->
        Mix.shell().info("No suitable articles.")

      {:error, reason} ->
        Mix.raise("could not typeset the issue: #{reason}")
    end
  end
end
