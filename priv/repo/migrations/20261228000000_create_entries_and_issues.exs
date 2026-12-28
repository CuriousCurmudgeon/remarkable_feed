defmodule RemarkableFeed.Repo.Migrations.CreateEntriesAndIssues do
  use Ecto.Migration

  def change do
    create table(:issues) do
      add(:date, :date, null: false)
      add(:pdf_path, :string, null: false)
      add(:uploaded_at, :utc_datetime)
      timestamps(type: :utc_datetime)
    end

    create(unique_index(:issues, [:date]))

    create table(:entries) do
      add(:feed, :string, null: false)
      add(:url, :string, null: false)
      add(:url_key, :string, null: false)
      add(:title, :string, null: false)
      add(:author, :string)
      add(:published_on, :date)
      add(:feed_html, :text)
      add(:article_html, :text)
      add(:word_count, :integer)
      add(:truncated, :boolean, null: false, default: false)
      add(:extract_error, :string)
      add(:extract_attempts, :integer, null: false, default: 0)
      add(:issue_id, references(:issues, on_delete: :nilify_all))
      add(:position, :integer)
      timestamps(type: :utc_datetime)
    end

    create(unique_index(:entries, [:url_key]))
    create(index(:entries, [:feed]))
    create(index(:entries, [:issue_id]))
  end
end
