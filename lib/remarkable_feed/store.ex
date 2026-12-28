defmodule RemarkableFeed.Store do
  @moduledoc "Reads and writes entries and issues."

  import Ecto.Query
  alias RemarkableFeed.{Entry, Extractor, Issue, Repo, Url}

  # Give up on an entry whose page keeps failing.
  @max_attempts 3

  @doc "Saves items not seen before. Returns how many were new."
  def save_items(feed_name, items) do
    now = DateTime.utc_now(:second)

    items
    |> Enum.map(fn item ->
      %{
        feed: feed_name,
        url: item.url,
        url_key: Url.key(item.url),
        title: item.title,
        author: item.author,
        published_on: item.published_on,
        feed_html: item.html,
        inserted_at: now,
        updated_at: now
      }
    end)
    |> Enum.chunk_every(100)
    |> Enum.map(fn rows ->
      {count, _} =
        Repo.insert_all(Entry, rows, on_conflict: :nothing, conflict_target: :url_key)

      count
    end)
    |> Enum.sum()
  end

  @doc """
  Entries that could go in an issue, without their large HTML fields. Entries
  already known to be unusable are left out.
  """
  def candidates(min_words) do
    Repo.all(
      from e in Entry,
        where: is_nil(e.issue_id) and e.extract_attempts < @max_attempts,
        where: is_nil(e.word_count) or (e.word_count >= ^min_words and not e.truncated),
        select: struct(e, [:id, :feed, :url, :title, :published_on, :word_count])
    )
  end

  @doc "The date each feed was last used, as `%{name => date}`."
  def last_used do
    Repo.all(
      from e in Entry,
        join: i in assoc(e, :issue),
        group_by: e.feed,
        select: {e.feed, max(i.date)}
    )
    |> Map.new()
  end

  def get_entries(ids) do
    entries = Repo.all(from e in Entry, where: e.id in ^ids) |> Map.new(&{&1.id, &1})
    Enum.map(ids, &Map.fetch!(entries, &1))
  end

  @doc "Extracts the entry unless that was already done, and saves the outcome."
  def ensure_extracted(%Entry{word_count: count} = entry, _) when is_integer(count), do: entry

  def ensure_extracted(%Entry{} = entry, full_text) do
    changes =
      try do
        Extractor.extract(entry, full_text)
      rescue
        # One strange page must not end the run.
        error -> {:error, Exception.message(error)}
      end
      |> case do
        {:ok, result} -> Map.put(result, :extract_error, nil)
        {:error, reason} -> failure(entry, reason)
      end

    entry |> Ecto.Changeset.change(changes) |> Repo.update!()
  end

  @doc "Rules the entry out for good, such as when it can't be typeset."
  def reject!(%Entry{} = entry, reason) do
    entry
    |> Ecto.Changeset.change(extract_error: clip(reason), extract_attempts: @max_attempts)
    |> Repo.update!()
  end

  defp failure(entry, reason),
    do: %{extract_error: clip(reason), extract_attempts: entry.extract_attempts + 1}

  defp clip(reason), do: String.slice(reason, 0, 250)

  def get_issue(date), do: Repo.get_by(Issue, date: date) |> Repo.preload(:entries)

  @doc "Issues that were built but never reached the tablet, oldest first."
  def pending_issues do
    Repo.all(from i in Issue, where: is_nil(i.uploaded_at), order_by: i.date)
    |> Repo.preload(:entries)
  end

  @doc "Records a built issue and reserves its entries, in order."
  def create_issue!(date, pdf_path, entries) do
    {:ok, issue} =
      Repo.transaction(fn ->
        issue = Repo.insert!(%Issue{date: date, pdf_path: pdf_path})

        for {entry, position} <- Enum.with_index(entries) do
          entry
          |> Ecto.Changeset.change(issue_id: issue.id, position: position)
          |> Repo.update!()
        end

        issue
      end)

    issue
  end

  def mark_uploaded!(%Issue{} = issue),
    do: issue |> Ecto.Changeset.change(uploaded_at: DateTime.utc_now(:second)) |> Repo.update!()
end
