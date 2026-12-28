defmodule RemarkableFeed.Selection do
  @moduledoc """
  Picks the articles for an issue, by fixed rules and without side effects.

  Entries are ranked, then taken in order while they fit:

    1. Feeds used in the last `cooldown_days` go behind all others.
    2. Fresh posts go before the backlog.
    3. Then by score: the feed's weight times the days since it was last used,
       up to 14. Weighty feeds come up more often without crowding others out.
    4. Then newest first.
  """

  @max_gap 14

  @type measure :: (map -> {:ok, words :: integer} | :skip)

  @doc """
  Chooses entries in reading order.

  Word counts are often unknown until an article is extracted, so `measure` is
  called only for entries that could be taken; it returns `:skip` for unusable ones.

  `feeds` maps a name to its config, and `last_used` maps it to a date. Entries
  from feeds no longer configured are ignored.
  """
  @spec choose([map], %{String.t() => map}, %{String.t() => Date.t()}, Date.t(), keyword, measure) ::
          [map]
  def choose(entries, feeds, last_used, date, opts, measure) do
    entries
    |> rank(feeds, last_used, date, opts)
    |> Enum.reduce_while({[], 0}, fn entry, {chosen, total} ->
      with false <- Enum.any?(chosen, &(&1.feed == entry.feed)),
           {:ok, words} when is_integer(words) <- measure.(entry),
           true <- words >= opts[:min_words],
           # An article longer than the whole cap goes out alone.
           true <- chosen == [] or total + words <= opts[:max_issue_words] do
        chosen = [entry | chosen]
        total = total + words
        full? = length(chosen) == opts[:slots] or total >= opts[:max_issue_words]
        {if(full?, do: :halt, else: :cont), {chosen, total}}
      else
        _ -> {:cont, {chosen, total}}
      end
    end)
    |> then(fn {chosen, _} -> Enum.reverse(chosen) end)
  end

  @doc "Usable entries, best first."
  def rank(entries, feeds, last_used, date, opts) do
    entries
    |> Enum.filter(&(feeds[&1.feed] && (fresh?(&1, date, opts) or feeds[&1.feed].backlog)))
    |> Enum.sort_by(fn entry ->
      gap = gap(last_used[entry.feed], date)

      {
        gap < opts[:cooldown_days],
        not fresh?(entry, date, opts),
        -feeds[entry.feed].weight * gap,
        -Date.to_gregorian_days(entry.published_on || ~D[1970-01-01]),
        entry.id
      }
    end)
  end

  defp fresh?(%{published_on: nil}, _, _), do: false
  defp fresh?(entry, date, opts), do: Date.diff(date, entry.published_on) <= opts[:fresh_days]

  defp gap(nil, _), do: @max_gap
  defp gap(used, date), do: date |> Date.diff(used) |> max(0) |> min(@max_gap)
end
