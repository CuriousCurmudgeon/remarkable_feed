defmodule RemarkableFeed.FeedParserTest do
  use ExUnit.Case, async: true

  import RemarkableFeed.Fixtures
  alias RemarkableFeed.{Encoding, FeedParser}

  @base "https://example.com/feed/"

  test "RSS: picks the longest body, resolves links, drops items without one" do
    assert {:ok, [first, second, third]} = FeedParser.parse(fixture("rss.xml"), @base)

    assert first.title == "Tom & Jerry return"
    assert first.author == "Ann Author"
    assert first.published_on == ~D[2026-11-10]
    assert first.html == "<p>The full text is here, and it is longer.</p>"

    assert second.url == "https://example.com/protocol-relative"
    assert second.html == "<p>Full text in description.</p>"
    assert second.published_on == nil

    assert third.url == "https://example.com/guid"
  end

  test "Atom: alternate links, nested authors, summary and XHTML bodies" do
    assert {:ok, [first, second]} = FeedParser.parse(fixture("atom.xml"), @base)

    assert first.url == "https://example.com/posts/1"
    assert first.author == "Bo Writer"
    assert first.published_on == ~D[2026-11-10]
    assert first.html =~ "Full text in summary"

    assert second.url == "https://example.com/feed/posts/2"
    assert second.html =~ "<p>One &lt; two <b>bold</b><br>next</p>"
  end

  test "JSON Feed" do
    assert {:ok, [first, second]} = FeedParser.parse(fixture("feed.json"), @base)
    assert %{title: "JSON post", author: "Cy", published_on: ~D[2026-10-02]} = first
    assert %{title: "Untitled", url: "https://example.com/id-only"} = second
  end

  test "ISO-8859-1 feeds, with windows-1252 quotes" do
    assert {:ok, [item]} =
             "latin1.xml" |> fixture() |> Encoding.to_utf8() |> FeedParser.parse(@base)

    assert item.title == "Café “crème”"
  end

  test "a web page or broken XML is an error, not a crash" do
    assert {:error, _} = FeedParser.parse("<html><body>Hi</body></html>", @base)
    assert {:error, _} = FeedParser.parse("<!DOCTYPE html><html><p>Hi<br></html>", @base)
    assert {:error, _} = FeedParser.parse("", @base)
    assert {:error, _} = FeedParser.parse("{}", @base)
  end

  test "dates" do
    assert FeedParser.parse_date("Sat, 3 January 2026 10:00 GMT") == ~D[2026-01-03]
    assert FeedParser.parse_date("2026-02-31") == nil
    assert FeedParser.parse_date("soon") == nil
  end
end
