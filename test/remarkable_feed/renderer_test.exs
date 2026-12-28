defmodule RemarkableFeed.RendererTest do
  use ExUnit.Case, async: true

  import RemarkableFeed.Fixtures
  alias RemarkableFeed.{Html, Http, Images, Markup, Renderer}
  alias Vix.Vips.{Image, Operation}

  defp entry(html, extra \\ %{}) do
    Map.merge(
      %{
        title: "A title",
        feed: "Feed",
        author: "Ann",
        url: "https://example.com/a",
        published_on: ~D[2026-12-01],
        word_count: 2_000,
        article_html: html
      },
      extra
    )
  end

  defp pdf_text(pdf) do
    path = Path.join(System.tmp_dir!(), "rf-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, pdf)
    {text, 0} = System.cmd("pdftotext", ["-layout", path, "-"])
    File.rm!(path)
    text
  end

  defp png(width, height) do
    {:ok, image} = Operation.black(width, height, bands: 4)
    {:ok, png} = Image.write_to_buffer(image, ".png")
    png
  end

  test "hostile text is printed as it is, never run" do
    hostile =
      ~S|<%= File.write!("pwned", "x") %> #panic("no") \" ") #read("/etc/passwd") $x$ @ref // no|

    escaped = String.replace(hostile, "<", "&lt;")
    html = "<p>#{escaped}</p><pre>#{escaped}</pre><p><code>#{escaped}</code></p>"

    assert {:ok, article} =
             Renderer.prepare(entry(html, %{title: hostile, author: hostile, url: hostile}))

    assert {:ok, pdf} = Renderer.render([article], ~D[2026-12-28])

    refute File.exists?("pwned")
    # Line wrapping and zero-width break points differ, so compare without spaces.
    squash = &String.replace(&1, ~r/[\s\x{200B}]/u, "")
    text = squash.(pdf_text(pdf))

    for part <- ["<%=File.write!", "#panic(", "#read(", "$x$", "@ref"] do
      assert text =~ squash.(part), part
    end
  end

  test "every kind of element typesets" do
    html = """
    <h1>A title</h1><h2>Two</h2><h6>Six</h6><p>a<b>b</b><i>c</i><sup>1</sup><sub>2</sub><s>d</s><br>e</p>
    <ul><li>one<ol><li>nested</li></ol></li><li></li></ul><ul></ul><hr>
    <blockquote><p>quoted</p></blockquote><dl><dt>t</dt><dd>d</dd></dl>
    <table><tr><th>h</th><th>i</th></tr><tr><td>only one</td></tr></table><table></table>
    <table><tr><td>layout</td></tr></table><p>#{String.duplicate("x", 400)}</p><p></p><h2></h2>
    """

    assert {:ok, article} = Renderer.prepare(entry(html))
    assert {:ok, pdf} = Renderer.render([article, article], ~D[2026-12-28])
    text = pdf_text(pdf)
    assert text =~ "Monday, 28 December 2026"
    assert text =~ "nested"
    assert text =~ "Notes: A title"
  end

  test "a heading that repeats the title is dropped" do
    {:ok, article} =
      Renderer.prepare(entry("<div><h1>A  Title!</h1><p>Body</p><h2>Other</h2></div>"))

    refute article.body =~ "Title!"
    assert article.body =~ "Other"
  end

  test "code keeps its line breaks" do
    assert Markup.render(Html.parse("<pre>\n\na\n  b\n</pre>")) =~ ~s|"a\n  b"|
  end

  test "images are fetched, shrunk to grey JPEG, and a bad one is left out" do
    Req.Test.stub(Http, fn conn ->
      case conn.request_path do
        "/good.png" -> Plug.Conn.send_resp(conn, 200, png(2_000, 1_000))
        "/pixel.png" -> Plug.Conn.send_resp(conn, 200, png(1, 1))
        "/bad.png" -> Plug.Conn.send_resp(conn, 200, "not an image")
      end
    end)

    html =
      for name <- ~w(good pixel bad),
          into: "",
          do: ~s|<img src="https://e.com/#{name}.png" alt="alt #{name}">|

    ExUnit.CaptureLog.capture_log(fn ->
      send(self(), Renderer.prepare(entry(html)))
    end)

    assert_received {:ok, article}
    assert [{key, <<0xFF, 0xD8, _::binary>> = jpeg}] = article.assets
    assert article.body =~ ~s|#picture("#{key}", 2000, 1000)|
    assert article.body =~ "[Image: alt bad]"

    {:ok, image} = Image.new_from_buffer(jpeg)
    assert {Image.width(image), Image.bands(image)} == {964, 1}
    # Transparent black must come out white, not black.
    {:ok, average} = Operation.avg(image)
    assert average > 250
  end

  test "tall images fit the page height" do
    assert {:ok, %{data: data, height: 5_000}} = Images.prepare(png(500, 5_000))
    {:ok, image} = Image.new_from_buffer(data)
    assert Image.height(image) == 1_256
  end

  test "a long article spans pages without failing" do
    assert {:ok, article} = Renderer.prepare(entry(prose(5_000)))
    assert {:ok, _} = Renderer.render([article], ~D[2026-12-28])
  end
end
