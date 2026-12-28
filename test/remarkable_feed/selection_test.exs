defmodule RemarkableFeed.SelectionTest do
  use ExUnit.Case, async: true
  alias RemarkableFeed.Selection

  @today ~D[2026-12-28]
  @opts [slots: 3, min_words: 1_500, max_issue_words: 15_000, fresh_days: 14, cooldown_days: 3]
  @feeds Map.new(
           [{"A", 3, true}, {"B", 3, true}, {"C", 1, true}, {"D", 1, true}, {"News", 3, false}],
           fn {name, weight, backlog} -> {name, %{weight: weight, backlog: backlog}} end
         )

  defp entry(id, feed, days_old, words \\ 2_000),
    do: %{
      id: id,
      feed: feed,
      published_on: days_old && Date.add(@today, -days_old),
      word_count: words
    }

  defp choose(entries, last_used \\ %{}) do
    entries
    |> Selection.choose(@feeds, last_used, @today, @opts, fn
      %{word_count: nil} -> :skip
      entry -> {:ok, entry.word_count}
    end)
    |> Enum.map(& &1.id)
  end

  test "fresh posts first, then backlog, then weight" do
    assert choose([entry(1, "A", 500), entry(2, "C", 5), entry(3, "B", 90), entry(4, "D", 90)]) ==
             [2, 3, 1]
  end

  test "one article per feed, three per issue" do
    assert choose([entry(1, "A", 1), entry(2, "A", 2), entry(3, "B", 1)]) == [1, 3]
  end

  test "short, unusable, unknown-feed and stale no-backlog entries are left out" do
    entries = [
      entry(1, "A", 1, 1_499),
      entry(2, "B", 1, nil),
      entry(3, "Gone", 1),
      entry(4, "News", 15),
      entry(5, "C", nil)
    ]

    assert choose(entries) == [5]
  end

  test "a feed used in the last few days gives way, but still fills a gap" do
    entries = [entry(1, "A", 1), entry(2, "C", 300), entry(3, "D", 300), entry(4, "B", 300)]
    assert choose(entries, %{"A" => ~D[2026-12-27]}) == [4, 2, 3]
    assert choose(Enum.take(entries, 2), %{"A" => ~D[2026-12-27]}) == [2, 1]
    assert hd(choose(entries, %{"A" => ~D[2026-12-25]})) == 1
  end

  test "the word cap skips what doesn't fit; an oversized article goes alone" do
    assert choose([entry(1, "A", 1, 9_000), entry(2, "B", 2, 7_000), entry(3, "C", 1, 6_000)]) ==
             [1, 3]

    assert choose([entry(1, "A", 1, 20_000), entry(2, "B", 2)]) == [1]
    assert choose([entry(1, "A", 1), entry(2, "B", 2, 20_000)]) == [1]
  end

  test "stops measuring once the issue is full" do
    entries = for {feed, id} <- Enum.with_index(["A", "B", "C", "D"]), do: entry(id, feed, 1)

    Selection.choose(entries, @feeds, %{}, @today, @opts, fn entry ->
      send(self(), {:measured, entry.id})
      {:ok, 2_000}
    end)

    assert_received {:measured, 2}
    refute_received {:measured, 3}
  end
end
