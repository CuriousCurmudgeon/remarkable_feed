import Config

# Your own list if there is one, otherwise the example.
feeds_file =
  Enum.find(["feeds.exs", "feeds.example.exs"], &File.exists?(Path.join(__DIR__, &1)))

{feeds, _} = Code.eval_file(feeds_file, __DIR__)
feeds = Enum.map(feeds, &Map.merge(%{weight: 1, full_text: :auto, backlog: true}, &1))

# ~/.local/share/remarkable_feed on Linux, unless XDG_DATA_HOME says otherwise.
data_dir = :filename.basedir(:user_data, "remarkable_feed")

config :remarkable_feed,
  ecto_repos: [RemarkableFeed.Repo],
  feeds: feeds,
  data_dir: data_dir,
  uploader: RemarkableFeed.Uploader.Rmapi,
  remote_dir: "/Daily",
  selection: [
    slots: 3,
    min_words: 1_500,
    max_issue_words: 15_000,
    fresh_days: 14,
    cooldown_days: 3
  ],
  # Pages fetched per run while looking for articles.
  max_page_fetches: 40

config :remarkable_feed, RemarkableFeed.Repo,
  database: Path.join(data_dir, "feed.db"),
  log: false

config :logger, :default_formatter, format: "$time [$level] $message\n"
config :logger, level: :info

if config_env() == :test, do: import_config("test.exs")
