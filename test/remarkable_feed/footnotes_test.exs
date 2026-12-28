defmodule RemarkableFeed.FootnotesTest do
  use ExUnit.Case, async: true

  import RemarkableFeed.Fixtures
  alias RemarkableFeed.{Extractor, Footnotes, Html, Renderer}

  @url "https://example.com/posts/one"

  defp extract(html) do
    {:ok, result} = Extractor.extract(%{feed_html: prose(400) <> html, url: @url})
    result
  end

  defp placed(result), do: result.article_html |> Html.parse() |> Footnotes.place()

  defp find(nodes, tag), do: Html.find(nodes, [tag])
  defp words(node), do: [node] |> Html.text() |> String.split() |> Enum.join(" ")
  defp notes(nodes), do: for(n <- find(nodes, :footnote), do: {Html.attr(n, "label"), words(n)})

  defp render(result) do
    {:ok, article} =
      Renderer.prepare(%{
        title: "A title",
        feed: "Feed",
        author: nil,
        url: @url,
        published_on: nil,
        word_count: result.word_count,
        article_html: result.article_html
      })

    # Twice, because the notes of two articles must not get mixed up.
    {:ok, pdf} = Renderer.render([article, article], ~D[2026-12-28])
    path = Path.join(System.tmp_dir!(), "rf-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, pdf)
    {text, 0} = System.cmd("pdftotext", ["-layout", path, "-"])
    File.rm!(path)
    String.split(text, "\f")
  end

  describe "each kind of markup" do
    for {name, html} <- [
          {"a list with links back",
           ~s|<p>Text<sup id="r1"><a href="#fn:1">1</a></sup></p><div class="footnotes"><hr><ol><li id="fn:1"><p>The note. <a href="#r1">↩︎</a></p></li></ol></div>|},
          {"full URLs, and a heading",
           ~s|<p>Text<sup><a href="https://www.example.com/posts/one/?utm_source=rss#fn1" id="r1">[1]</a></sup></p><h2>Footnotes</h2><section><ol><li id="fn1">The note. <a href="#r1">[return]</a></li></ol></section>|},
          {"a numbered paragraph",
           ~s|<p>Text<a class="footref" id="r-1" href="#footnote-1">1</a></p><hr><p id="footnote-1"><a href="#r-1">1</a>: The note.</p>|},
          {"Substack",
           ~s|<p>Text<a class="footnote-anchor" id="a-1" href="#footnote-1">1</a></p><div class="footnote"><a id="footnote-1" href="#a-1">1</a><div><p>The note.</p></div></div>|},
          {"an empty target in the note",
           ~s|<p>Text<sup><a href="#fn1">1</a></sup></p><ol><li><span id="fn1"></span>The note.<a href="#r1"></a></li></ol>|},
          {"Easy Footnotes, without the list",
           ~s|<p>Text<a href="#easy-footnote-bottom-1-2" title="The &lt;em&gt;note&lt;/em&gt;."><sup>1</sup></a></p>|},
          {"plain text", ~s|<p>Text [1]</p><p>More.</p><p>[1] The note.</p>|}
        ] do
      test name do
        nodes = unquote(html) |> extract() |> placed()
        assert notes(nodes) == [{"1", "The note."}]
        assert find(nodes, "hr") == [] and find(nodes, "h2") == [] and find(nodes, "ol") == []
        assert find(nodes, :endnotes) == []
      end
    end
  end

  test "links that aren't footnotes are left alone" do
    html = """
    <p><a href="#s1">1</a> <a href="https://other.com/x#fn1"><sup>2</sup></a>
    <sup><a href="#missing">3</a></sup> <sup><a href="#%zz">4</a></sup> x<sup>2</sup></p>
    <h2 id="s1">One</h2><ol><li id="fn1">Item</li></ol>
    """

    result = extract(html)
    assert notes(placed(result)) == []
    refute result.article_html =~ "FNREF"
    assert result.article_html =~ "<li>Item</li>"
  end

  test "plain numbers used more than once are left alone" do
    result = extract("<p>a [1]</p><p>[1] One.</p><p>b [1]</p><p>[1] Two.</p>")
    assert notes(placed(result)) == []
    assert result.article_html =~ "[1] Two."
  end

  test "several notes in one element stay where they are" do
    result =
      extract(
        ~s|<p>a<sup><a href="#n1">1</a></sup> b<sup><a href="#n2">2</a></sup></p><p><a id="n1"></a>1. One<br><a id="n2"></a>2. Two</p>|
      )

    assert notes(placed(result)) == []
    assert result.article_html =~ "2. Two"
  end

  test "notes are found on a page, and survive Readability" do
    html = """
    <html><body><div id="content"><h1>T</h1>#{prose(400)}
    <p>#{String.duplicate("Some words, and more. ", 10)}Marked<sup><a href="#fn1" id="r1">1</a></sup></p>
    <pre>code<a href="#fn2"><sup>2</sup></a>\n  end</pre>#{prose(100)}
    <ol class="footnotes"><li id="fn1">First.<a href="#r1">↩</a></li><li id="fn2">Second.</li></ol>
    </div></body></html>
    """

    nodes = html |> Extractor.from_page(@url) |> placed()
    assert notes(nodes) == [{"1", "First."}, {"2", "Second."}]
    # The marker follows the code instead of being part of it.
    assert nodes |> find("pre") |> Html.raw_text() == "code\n  end"
  end

  test "a cut-off article is noticed even with notes after it" do
    note = ~s|<ol><li id="fn1">The note.</li></ol>|
    html = ~s|<p>Text<sup><a href="#fn1">1</a></sup></p><p>Continue reading</p>| <> note

    # Long enough, so only the ending tells that it is an excerpt.
    assert Extractor.needs_fetch?(%{feed_html: prose(400) <> html, url: @url}, :auto)
  end

  test "notes are printed on the page that mentions them" do
    html = """
    <p>MARKER<sup><a href="#fn1">*</a></sup></p>#{prose(1_500)}
    <p>AGAIN<sup><a href="#fn1">*</a></sup></p>
    <ol><li id="fn1">SHORTNOTE with another<sup><a href="#fn2">7</a></sup></li>
    <li id="fn2">INNERNOTE and back<sup><a href="#fn1">*</a></sup></li></ol>
    """

    pages = render(extract(html))
    marked = Enum.filter(pages, &(&1 =~ "MARKER"))
    assert length(marked) == 2
    assert Enum.all?(marked, &(&1 =~ "SHORTNOTE" and &1 =~ "INNERNOTE"))
    assert Enum.count(pages, &(&1 =~ "SHORTNOTE")) == 2
  end

  test "a long note goes to the end, with page numbers both ways" do
    long = String.duplicate("word ", 300)

    html = """
    <p>MARKER<sup><a href="#fn1">5</a></sup></p>#{prose(1_500)}
    <ol><li id="fn1">LONGNOTE #{long}</li></ol>
    """

    pages = render(extract(html))
    marker = Enum.find_index(pages, &(&1 =~ "MARKER")) + 1
    note = Enum.find_index(pages, &(&1 =~ "LONGNOTE")) + 1
    assert note > marker
    assert Enum.at(pages, marker - 1) =~ "(p. #{note})"
    assert Enum.at(pages, note - 1) =~ ~r/Longer notes\s+5 \(p\. #{marker}\) LONGNOTE/
  end
end
