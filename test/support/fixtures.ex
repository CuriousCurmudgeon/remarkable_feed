defmodule RemarkableFeed.Fixtures do
  @dir Path.expand("../fixtures", __DIR__)

  def fixture(name), do: @dir |> Path.join(name) |> File.read!()

  @doc "HTML with about `count` words, in paragraphs of 50."
  def prose(count) do
    1..count
    |> Enum.chunk_every(50)
    |> Enum.map_join("\n", &("<p>" <> Enum.map_join(&1, " ", fn i -> "word#{i}" end) <> ".</p>"))
  end
end
