defmodule RemarkableFeed.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    File.mkdir_p!(Application.fetch_env!(:remarkable_feed, :data_dir))

    children = [
      RemarkableFeed.Repo,
      {Ecto.Migrator, repos: [RemarkableFeed.Repo], log_migrator_sql: false}
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: RemarkableFeed.Supervisor)
  end
end
