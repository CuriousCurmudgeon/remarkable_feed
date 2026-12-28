defmodule RemarkableFeed.StoreTest do
  use RemarkableFeed.DataCase
  alias RemarkableFeed.{Http, Store}

  defp item(n, extra \\ %{}) do
    Map.merge(
      %{
        title: "Post #{n}",
        url: "https://example.com/#{n}",
        author: nil,
        published_on: ~D[2026-12-01],
        html: prose(1_600)
      },
      extra
    )
  end

  test "saving the same post twice, or under another form of its URL, adds nothing" do
    assert Store.save_items("A", [item(1), item(2)]) == 2
    assert Store.save_items("A", [item(1), item(3)]) == 1
    assert Store.save_items("B", [item(1, %{url: "http://www.example.com/1/?utm_source=x"})]) == 0
  end

  test "candidates leave out used, short and cut-off entries" do
    Store.save_items("A", [item(1), item(2, %{html: prose(400)}), item(3)])
    [one, two, three] = Repo.all(Entry)
    Enum.each([one, two], &Store.ensure_extracted(&1, :auto))

    assert Enum.map(Store.candidates(1_500), & &1.id) == [one.id, three.id]

    Store.create_issue!(~D[2026-12-28], "x.pdf", [three])
    assert Enum.map(Store.candidates(1_500), & &1.id) == [one.id]
    assert Store.last_used() == %{"A" => ~D[2026-12-28]}
  end

  test "a page that keeps failing is given up on after three tries" do
    Req.Test.stub(Http, &Plug.Conn.send_resp(&1, 500, ""))
    Store.save_items("A", [item(1, %{html: ""})])

    for _ <- 1..2, do: Repo.one!(Entry) |> Store.ensure_extracted(:auto)
    assert [_] = Store.candidates(1_500)

    Repo.one!(Entry) |> Store.ensure_extracted(:auto)
    assert Store.candidates(1_500) == []
    assert Repo.one!(Entry).extract_error == "HTTP 500"
  end
end
