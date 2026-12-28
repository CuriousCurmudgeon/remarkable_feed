defmodule RemarkableFeed.MixProject do
  use Mix.Project

  def project do
    [
      app: :remarkable_feed,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      mod: {RemarkableFeed.Application, []}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:ecto_sqlite3, "~> 0.27"},
      {:lazy_html, "~> 0.1"},
      {:readability, "~> 0.13"},
      {:req, "~> 0.7"},
      {:saxy, "~> 1.7"},
      {:typst, "~> 0.5"},
      {:vix, "~> 0.46"},
      {:mox, "~> 1.3", only: :test},
      {:plug, "~> 1.18", only: :test}
    ]
  end
end
