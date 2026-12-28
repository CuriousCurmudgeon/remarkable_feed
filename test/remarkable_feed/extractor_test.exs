defmodule RemarkableFeed.ExtractorTest do
  use ExUnit.Case, async: true

  import RemarkableFeed.Fixtures
  alias RemarkableFeed.{Extractor, Html, Http}

  @url "https://example.com/posts/one"

  defp page(body), do: "<html><head><title>T</title></head><body>#{body}</body></html>"

  defp code_blocks(html),
    do: html |> Html.parse() |> Html.find(["pre"]) |> Enum.map(&Html.raw_text/1)

  describe "code blocks" do
    test "highlighted blocks survive with their line breaks and indentation" do
      source = fixture("highlighted_code.html")
      expected = source |> LazyHTML.from_document() |> LazyHTML.to_tree() |> Html.find(["pre"])
      result = Extractor.from_page(source, @url)

      assert length(expected) == 3
      assert code_blocks(result.article_html) == Enum.map(expected, &Html.raw_text/1)
      assert hd(code_blocks(result.article_html)) =~ "\n  |> Enum.map(fn item ->\n    item"
      refute result.article_html =~ "CODEBLOCK"
      refute result.article_html =~ "Site footer"
      assert result.word_count > 300
      refute result.truncated
    end

    test "the fixture shows the problem: Readability alone flattens the code" do
      alone = "highlighted_code.html" |> fixture() |> Readability.article() |> List.wrap()
      refute Enum.any?(Html.find(alone, ["pre"]), &(Html.raw_text(&1) =~ "\n    item"))
    end

    test "a wrapper with a line-number gutter is reduced to the code" do
      html =
        page("""
        <article>#{prose(200)}
        <div class="tool"><table><tr><td><pre>1\n2</pre></td><td><pre>a = 1\n  b = 2</pre></td></tr></table></div>
        #{prose(200)}</article>
        """)

      assert code_blocks(Extractor.from_page(html, @url).article_html) == ["a = 1\n  b = 2"]
    end

    test "two blocks side by side are both kept" do
      html =
        page(
          "<article>#{prose(200)}<div><pre>one</pre><pre>two</pre></div>#{prose(200)}</article>"
        )

      assert code_blocks(Extractor.from_page(html, @url).article_html) == ["one", "two"]
    end
  end

  describe "choosing a source" do
    test "a complete feed body is used without a request" do
      # No stub is set, so a request would fail.
      assert {:ok, %{word_count: 400, truncated: false}} =
               Extractor.extract(%{feed_html: prose(400), url: @url})
    end

    test "short, cut-off and :always_fetch entries read the page" do
      Req.Test.stub(Http, &Req.Test.html(&1, page("<article>#{prose(2_000)}</article>")))

      for {body, mode} <- [
            {"Excerpt", :auto},
            {prose(500) <> "<p>Read full article</p>", :auto},
            {prose(500), :always_fetch}
          ] do
        assert {:ok, %{word_count: 2_000}} =
                 Extractor.extract(%{feed_html: body, url: @url}, mode)
      end
    end

    test "a page that fails is an error" do
      Req.Test.stub(Http, &Plug.Conn.send_resp(&1, 404, ""))
      assert {:error, "HTTP 404"} = Extractor.extract(%{feed_html: "", url: @url})
    end
  end

  test "truncated? spots excerpts and paywalls, not ordinary endings" do
    long = String.duplicate("Some words here. ", 100)

    for ending <- [
          "and then […]",
          "and then…",
          "Read the full article »",
          "Continue reading",
          "This post is for paid subscribers Subscribe Sign in",
          "Keep reading with a 7-day free trial",
          "Read more →"
        ] do
      assert Extractor.truncated?(long <> ending), ending
      assert Extractor.truncated?(ending), ending
    end

    for ending <- [
          "The end.",
          "I hope you will read more books this year, as I did.",
          "The post Foo appeared first on Bar."
        ] do
      refute Extractor.truncated?(long <> ending), ending
    end
  end

  test "images get absolute URLs, lazy sources win, and clutter is removed" do
    body = """
    #{prose(400)}
    <h2>Heading <a href="#heading">#</a></h2>
    <img src="/a.png" onclick="x()" alt="A">
    <img src="data:image/gif;base64,AA" data-src="b.jpg">
    <img srcset="s.jpg 100w, https://cdn.example.com/w_9,h_9/l.jpg 900w">
    <img src="data:image/gif;base64,AA">
    <script>alert(1)</script>
    """

    {:ok, %{article_html: html}} = Extractor.extract(%{feed_html: body, url: @url})
    sources = html |> Html.parse() |> Html.find(["img"]) |> Enum.map(&Html.attr(&1, "src"))

    assert sources == [
             "https://example.com/a.png",
             "https://example.com/posts/b.jpg",
             "https://cdn.example.com/w_9,h_9/l.jpg"
           ]

    refute html =~ "onclick"
    refute html =~ "alert"
    refute html =~ "#</a>"
  end
end
