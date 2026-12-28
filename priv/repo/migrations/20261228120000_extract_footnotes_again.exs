defmodule RemarkableFeed.Repo.Migrations.ExtractFootnotesAgain do
  use Ecto.Migration

  # Articles extracted before footnotes were supported have lost them. Those that
  # may have some, and weren't sent yet, are extracted again when next considered.
  def up do
    execute("""
    UPDATE entries SET article_html = NULL, word_count = NULL, truncated = 0
    WHERE issue_id IS NULL AND article_html IS NOT NULL AND (
      article_html LIKE '%footnote%' OR article_html LIKE '%#fn%' OR
      article_html LIKE '%<sup>%' OR article_html LIKE '%[1]%' OR article_html LIKE '%[0]%')
    """)
  end

  def down, do: :ok
end
