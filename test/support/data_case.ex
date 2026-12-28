defmodule RemarkableFeed.DataCase do
  use ExUnit.CaseTemplate

  using do
    quote do
      alias RemarkableFeed.{Entry, Issue, Repo}
      import RemarkableFeed.Fixtures
    end
  end

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(RemarkableFeed.Repo)
    # Fetches run in tasks, which must see the same connection.
    Ecto.Adapters.SQL.Sandbox.mode(RemarkableFeed.Repo, {:shared, self()})
  end
end
