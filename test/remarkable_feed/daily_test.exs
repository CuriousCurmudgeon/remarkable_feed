defmodule RemarkableFeed.DailyTest do
  use RemarkableFeed.DataCase

  import Mox
  alias RemarkableFeed.{Builder, Daily, Http, Store, UploaderMock}

  @monday ~D[2026-12-28]
  @tuesday ~D[2026-12-29]

  setup :verify_on_exit!

  setup do
    feeds =
      for name <- ["A", "B"],
          do: %{
            name: name,
            url: "https://#{String.downcase(name)}.com/feed",
            weight: 1,
            full_text: :auto,
            backlog: true
          }

    old_feeds = Application.fetch_env!(:remarkable_feed, :feeds)
    old_dir = Application.fetch_env!(:remarkable_feed, :data_dir)
    dir = Path.join(old_dir, "daily-#{System.unique_integer([:positive])}")
    Application.put_env(:remarkable_feed, :feeds, feeds)
    Application.put_env(:remarkable_feed, :data_dir, dir)

    on_exit(fn ->
      Application.put_env(:remarkable_feed, :feeds, old_feeds)
      Application.put_env(:remarkable_feed, :data_dir, old_dir)
      File.rm_rf!(dir)
    end)

    # Feed B is always down, which must not stop anything.
    Req.Test.stub(Http, fn
      %{host: "a.com"} = conn -> Plug.Conn.send_resp(conn, 200, rss())
      conn -> Plug.Conn.send_resp(conn, 503, "")
    end)

    :ok
  end

  defp rss do
    items =
      for n <- 1..3 do
        "<item><title>Post #{n}</title><link>https://a.com/#{n}</link>" <>
          "<pubDate>#{n} Dec 2026</pubDate><description><![CDATA[#{prose(1_600)}]]></description></item>"
      end

    "<rss><channel>#{items}</channel></rss>"
  end

  test "sends one issue a day and never repeats an article" do
    expect(UploaderMock, :upload, 2, fn path, "/Daily" ->
      assert "%PDF" <> _ = File.read!(path)
      :ok
    end)

    assert Daily.run(@monday) == {:ok, :sent}
    assert Daily.run(@monday) == {:ok, :already_sent}
    assert Daily.run(@tuesday) == {:ok, :sent}

    titles =
      for date <- [@monday, @tuesday], entry <- Store.get_issue(date).entries, do: entry.title

    assert titles == ["Post 3", "Post 2"]
  end

  test "a failed upload keeps the issue, blocks new ones, and is retried" do
    expect(UploaderMock, :upload, 2, fn _, _ -> {:error, "cloud changed"} end)

    assert {:error, reason} = Daily.run(@monday)
    assert reason =~ "cloud changed"
    issue = Store.get_issue(@monday)
    assert issue.uploaded_at == nil
    assert File.exists?(issue.pdf_path)

    assert {:error, _} = Daily.run(@tuesday)
    assert Store.get_issue(@tuesday) == nil

    # A lost PDF is made again before the retry.
    File.rm!(issue.pdf_path)

    expect(UploaderMock, :upload, 2, fn path, _ ->
      assert File.exists?(path)
      send(self(), {:uploaded, Path.basename(path)})
      :ok
    end)

    assert Daily.run(@tuesday) == {:ok, :sent}
    assert_received {:uploaded, "2026-12-28.pdf"}
    assert_received {:uploaded, "2026-12-29.pdf"}
  end

  test "simulation marks nothing as used" do
    RemarkableFeed.Feeds.refresh()
    issues = Builder.simulate(@monday, 4)
    assert Enum.map(issues, fn {_, entries} -> length(entries) end) == [1, 1, 1, 0]
    assert length(Store.candidates(1_500)) == 3
  end

  test "nothing to send is not an error" do
    Req.Test.stub(Http, &Plug.Conn.send_resp(&1, 503, ""))
    assert Daily.run(@monday) == {:ok, :empty}
  end
end
