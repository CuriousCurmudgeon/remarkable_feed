defmodule RemarkableFeed.Daily do
  @moduledoc """
  The daily run: fetch, retry anything not yet delivered, then build and send
  today's issue. Safe to run more than once a day.
  """

  require Logger
  alias RemarkableFeed.{Builder, Feeds, Store}

  @spec run(Date.t()) :: {:ok, :sent | :already_sent | :empty} | {:error, String.t()}
  def run(date) do
    # Fetch even when delivery is stuck: feeds drop old posts.
    Feeds.refresh()

    with :ok <- deliver_all(Store.pending_issues()) do
      if Store.get_issue(date), do: {:ok, :already_sent}, else: build_and_send(date)
    end
  end

  # Stops at the first failure, so a broken upload doesn't pile up new issues.
  defp deliver_all(issues) do
    Enum.reduce_while(issues, :ok, fn issue, :ok ->
      case deliver(issue) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp build_and_send(date) do
    case Builder.build(date, "#{date}.pdf") do
      {:ok, path, entries} ->
        for entry <- entries, do: Logger.info("picked #{entry.feed}: #{entry.title}")
        Store.create_issue!(date, path, entries)
        with :ok <- deliver(Store.get_issue(date)), do: {:ok, :sent}

      :empty ->
        {:ok, :empty}

      {:error, reason} ->
        {:error, "could not typeset the issue: #{reason}"}
    end
  end

  defp deliver(issue) do
    uploader = Application.fetch_env!(:remarkable_feed, :uploader)
    remote_dir = Application.fetch_env!(:remarkable_feed, :remote_dir)

    with :ok <- ensure_pdf(issue),
         :ok <- uploader.upload(issue.pdf_path, remote_dir) do
      Store.mark_uploaded!(issue)
      Logger.info("#{issue.date}: uploaded to #{remote_dir}")
      :ok
    else
      {:error, reason} -> {:error, "#{issue.date} not delivered: #{reason}"}
    end
  end

  defp ensure_pdf(issue) do
    if File.exists?(issue.pdf_path), do: :ok, else: Builder.rebuild(issue)
  end
end
