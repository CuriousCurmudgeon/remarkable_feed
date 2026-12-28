import Config

tmp = Path.expand("../tmp/test", __DIR__)

config :remarkable_feed,
  feeds: [],
  data_dir: tmp,
  uploader: RemarkableFeed.UploaderMock,
  req_options: [plug: {Req.Test, RemarkableFeed.Http}]

config :remarkable_feed, RemarkableFeed.Repo,
  database: Path.join(tmp, "test.db"),
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: 5

config :logger, level: :error
