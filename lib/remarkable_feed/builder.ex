defmodule RemarkableFeed.Builder do
  @moduledoc "Chooses articles and makes the day's PDF."

  require Logger
  alias RemarkableFeed.{Extractor, Feeds, Renderer, Selection, Store}

  @doc """
  Builds the issue for `date`. Returns `{:ok, pdf_path, entries}` or `:empty`.
  Nothing is marked as sent; that is the caller's job.
  """
  def build(date, file_name) do
    feeds = Map.new(Feeds.all(), &{&1.name, &1})

    case prepare(date, feeds, new_budget()) do
      [] ->
        :empty

      articles ->
        with {:ok, pdf} <- Renderer.render(articles, date) do
          {:ok, write!(pdf, file_name), Enum.map(articles, & &1.entry)}
        end
    end
  end

  @doc "Makes the PDF of a recorded issue again, from its stored articles."
  def rebuild(issue) do
    articles = for entry <- issue.entries, {:ok, article} <- [prepare_one(entry)], do: article

    with {:ok, pdf} <- Renderer.render(articles, issue.date) do
      write!(pdf, Path.basename(issue.pdf_path))
      :ok
    end
  end

  # An article that can't be typeset is ruled out and the choice is made again.
  defp prepare(date, feeds, budget) do
    results =
      date
      |> choose(feeds, budget)
      |> Task.async_stream(&prepare_one/1, timeout: :infinity)
      |> Enum.map(fn {:ok, result} -> result end)

    case for {:error, entry, reason} <- results, do: {entry, reason} do
      [] ->
        for {:ok, article} <- results, do: article

      failed ->
        for {entry, reason} <- failed do
          Logger.warning("#{entry.title}: can't be typeset, #{String.slice(reason, 0, 200)}")
          Store.reject!(entry, reason)
        end

        prepare(date, feeds, budget)
    end
  end

  defp prepare_one(entry) do
    case Renderer.prepare(entry) do
      {:ok, article} -> {:ok, article}
      {:error, reason} -> {:error, entry, reason}
    end
  rescue
    error -> {:error, entry, Exception.message(error)}
  end

  defp choose(date, feeds, budget) do
    selection_opts()[:min_words]
    |> Store.candidates()
    |> pick(Store.last_used(), date, feeds, budget)
    |> Enum.map(& &1.id)
    |> Store.get_entries()
  end

  @doc """
  Plays out `days` of issues from the stored entries, without making PDFs or
  marking anything used. Returns `[{date, entries}]`.
  """
  def simulate(start, days) do
    feeds = Map.new(Feeds.all(), &{&1.name, &1})
    state = {Store.last_used(), MapSet.new()}

    {issues, _} =
      Enum.map_reduce(0..(days - 1), state, fn offset, {last_used, sent} ->
        date = Date.add(start, offset)

        picked =
          selection_opts()[:min_words]
          |> Store.candidates()
          |> Enum.reject(&(&1.id in sent))
          |> pick(last_used, date, feeds, new_budget())

        last_used = Enum.reduce(picked, last_used, &Map.put(&2, &1.feed, date))
        sent = Enum.reduce(picked, sent, &MapSet.put(&2, &1.id))
        {{date, picked |> Enum.map(& &1.id) |> Store.get_entries()}, {last_used, sent}}
      end)

    issues
  end

  defp pick(candidates, last_used, date, feeds, budget) do
    Selection.choose(
      candidates,
      feeds,
      last_used,
      date,
      selection_opts(),
      &measure(&1, feeds, budget)
    )
  end

  defp selection_opts, do: Application.fetch_env!(:remarkable_feed, :selection)

  defp new_budget do
    budget = :counters.new(1, [])
    :counters.put(budget, 1, Application.fetch_env!(:remarkable_feed, :max_page_fetches))
    budget
  end

  defp measure(%{word_count: words}, _, _) when is_integer(words), do: {:ok, words}

  defp measure(%{id: id, feed: feed}, feeds, budget) do
    [entry] = Store.get_entries([id])
    full_text = feeds[feed].full_text

    if spend(budget, Extractor.needs_fetch?(entry, full_text)) do
      case Store.ensure_extracted(entry, full_text) do
        %{word_count: words, truncated: false} when is_integer(words) -> {:ok, words}
        _ -> :skip
      end
    else
      :skip
    end
  end

  defp spend(_, false), do: true

  defp spend(budget, true) do
    :counters.sub(budget, 1, 1)
    :counters.get(budget, 1) >= 0
  end

  defp write!(pdf, file_name) do
    dir = Path.join(Application.fetch_env!(:remarkable_feed, :data_dir), "issues")
    File.mkdir_p!(dir)
    path = Path.join(dir, file_name)
    File.write!(path, pdf)
    path
  end
end
