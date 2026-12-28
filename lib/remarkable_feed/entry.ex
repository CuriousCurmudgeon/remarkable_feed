defmodule RemarkableFeed.Entry do
  @moduledoc """
  One post from a feed.

  `article_html` and `word_count` are empty until the entry is extracted.
  An entry with an `issue_id` has been used and is never picked again.
  """
  use Ecto.Schema

  schema "entries" do
    field :feed, :string
    field :url, :string
    field :url_key, :string
    field :title, :string
    field :author, :string
    field :published_on, :date
    field :feed_html, :string
    field :article_html, :string
    field :word_count, :integer
    field :truncated, :boolean, default: false
    field :extract_error, :string
    field :extract_attempts, :integer, default: 0
    field :position, :integer
    belongs_to :issue, RemarkableFeed.Issue
    timestamps(type: :utc_datetime)
  end
end
