defmodule RemarkableFeed.Issue do
  @moduledoc "One day's PDF. `uploaded_at` stays empty until it is on the tablet's cloud."
  use Ecto.Schema

  schema "issues" do
    field :date, :date
    field :pdf_path, :string
    field :uploaded_at, :utc_datetime
    has_many :entries, RemarkableFeed.Entry, preload_order: [asc: :position]
    timestamps(type: :utc_datetime)
  end
end
