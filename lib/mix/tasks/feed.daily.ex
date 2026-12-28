defmodule Mix.Tasks.Feed.Daily do
  @shortdoc "Builds today's issue and uploads it to the tablet"
  @moduledoc """
  The scheduled job. Retries undelivered issues first, then sends today's.
  Exits with an error when something could not be delivered, so systemd retries.

      mix feed.daily
  """
  use Mix.Task

  @requirements ["app.start"]

  @impl true
  def run(_args) do
    case RemarkableFeed.Daily.run(NaiveDateTime.to_date(NaiveDateTime.local_now())) do
      {:ok, :sent} -> Mix.shell().info("Today's issue is on its way to the tablet.")
      {:ok, :already_sent} -> Mix.shell().info("Today's issue was already sent.")
      {:ok, :empty} -> Mix.shell().info("No suitable articles today.")
      {:error, reason} -> Mix.raise(reason)
    end
  end
end
