defmodule RemarkableFeed.UrlTest do
  use ExUnit.Case, async: true
  alias RemarkableFeed.Url

  test "key ignores differences that don't change the article" do
    key = Url.key("https://example.com/post")
    assert Url.key("http://www.Example.com/post/?utm_source=rss&utm_medium=x#top") == key
    refute Url.key("https://example.com/post?id=2") == key
    refute Url.key("https://example.com/Post") == key
  end

  test "resolve only returns web URLs" do
    assert Url.resolve("//a.com/x y", "https://b.com") == "https://a.com/x%20y"
    assert Url.resolve("../i.png", "https://b.com/a/b/") == "https://b.com/a/i.png"
    assert Url.resolve("javascript:alert(1)", "https://b.com") == nil
    assert Url.resolve("data:image/png;base64,AA", "https://b.com") == nil
    assert Url.resolve(nil, "https://b.com") == nil
  end
end
