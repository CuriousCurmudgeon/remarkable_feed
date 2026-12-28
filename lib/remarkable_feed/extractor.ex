defmodule RemarkableFeed.Extractor do
  @moduledoc """
  Gets the full text of an entry, from the feed body when it looks complete
  and from the article's page otherwise.
  """

  alias RemarkableFeed.{Footnotes, Html, Http, Url}

  # A shorter feed body is assumed to be an excerpt.
  @min_feed_words 300

  @drop ~w(script style template noscript iframe object embed form button input select
           textarea nav svg video audio canvas link meta dialog)
  @anchor_marks ["", "#", "¶", "§", "🔗", "∞", "Permalink", "Link to heading"]

  @type result :: %{article_html: String.t(), word_count: integer, truncated: boolean}

  @doc "`full_text` is `:auto` or `:always_fetch`, from the feed's config."
  @spec extract(%{feed_html: String.t() | nil, url: String.t()}, atom) ::
          {:ok, result} | {:error, String.t()}
  def extract(entry, full_text \\ :auto) do
    from_feed = from_feed(entry)

    if full_text == :auto and complete?(from_feed) do
      {:ok, from_feed}
    else
      with {:ok, from_page} <- fetch_page(entry.url) do
        {:ok, better(from_feed, from_page)}
      end
    end
  end

  @doc "Whether extracting this entry needs a network request."
  def needs_fetch?(entry, full_text),
    do: full_text == :always_fetch or not complete?(from_feed(entry))

  defp from_feed(entry) do
    {tree, footnotes} = (entry.feed_html || "") |> Html.parse() |> Footnotes.take(entry.url)
    result(tree, footnotes, entry.url)
  end

  defp complete?(result), do: result.word_count >= @min_feed_words and not result.truncated

  # Extraction can go wrong and return a sidebar, so keep a longer feed body.
  defp better(%{truncated: false} = feed, page) when feed.word_count > page.word_count, do: feed
  defp better(_, page), do: page

  defp fetch_page(url) do
    with {:ok, response} <- Http.get(url) do
      {:ok, response |> Http.text() |> from_page(url)}
    end
  end

  @doc "Extracts the article from a whole web page."
  @spec from_page(String.t(), String.t()) :: result
  def from_page(html, url) do
    # Readability drops ids and lists of notes, so footnotes are taken out first.
    {tree, footnotes} =
      html |> LazyHTML.from_document() |> LazyHTML.to_tree() |> Footnotes.take(url)

    {tree, blocks} = take_code_blocks(tree)

    tree
    |> Html.serialise()
    |> Readability.article(page_url: url)
    |> List.wrap()
    |> Floki.raw_html()
    |> Html.parse()
    |> put_code_blocks(blocks)
    |> result(footnotes, url)
  end

  defp result(tree, footnotes, url) do
    notes = Map.new(footnotes.notes, fn {id, note} -> {id, clean(note, url)} end)
    {body, notes} = tree |> clean(url) |> Footnotes.put(%{footnotes | notes: notes})

    %{
      article_html: Html.serialise(body ++ notes),
      word_count: Html.word_count(body ++ notes),
      truncated: body |> Html.text() |> truncated?()
    }
  end

  # Readability destroys the whitespace in code, so each `<pre>` is swapped for
  # a paragraph while it runs. The filler words keep the paragraph from being
  # thrown out for being too short.
  @filler "is a block of source code that belongs to this article, and it stays here."

  defp take_code_blocks(tree) do
    {tree, blocks} = take(tree, [])
    {tree, blocks |> Enum.reverse() |> Map.new()}
  end

  defp take(nodes, blocks) when is_list(nodes), do: Enum.map_reduce(nodes, blocks, &take/2)

  defp take({"pre", _, _} = pre, blocks), do: placeholder(pre, blocks)

  # Highlighters wrap `<pre>` in divs, figures and line-number tables, which
  # Readability may drop as clutter. Replace the whole wrapper.
  defp take({tag, _, children} = node, blocks) when tag in ["div", "figure", "table"] do
    case Html.find(children, ["pre"]) do
      [_ | _] = pres ->
        if only_code?(node), do: placeholder(List.last(pres), blocks), else: descend(node, blocks)

      [] ->
        descend(node, blocks)
    end
  end

  defp take({_, _, _} = node, blocks), do: descend(node, blocks)
  defp take(other, blocks), do: {other, blocks}

  defp descend({tag, attrs, children}, blocks) do
    {children, blocks} = take(children, blocks)
    {{tag, attrs, children}, blocks}
  end

  # True when the wrapper holds one code block, plus at most a line-number gutter.
  defp only_code?(node) do
    pres = Html.find([node], ["pre"])
    gutters = pres |> Enum.drop(-1) |> Enum.map(&Html.raw_text/1)

    Html.word_count([node]) == pres |> Enum.map(&Html.word_count([&1])) |> Enum.sum() and
      length(gutters) <= 1 and Enum.all?(gutters, &(&1 =~ ~r/\A[\d\s]*\z/))
  end

  defp placeholder(pre, blocks) do
    key = "CODEBLOCK#{length(blocks)}X"
    {{"p", [], ["#{key} #{@filler}"]}, [{key, pre} | blocks]}
  end

  defp put_code_blocks(nodes, blocks) when is_list(nodes),
    do: Enum.map(nodes, &put_code_blocks(&1, blocks))

  defp put_code_blocks({"p", attrs, children}, blocks) do
    with [_, key] <- Regex.run(~r/\A\s*(CODEBLOCK\d+X) is a block/, Html.text(children)),
         %{^key => pre} <- blocks do
      pre
    else
      _ -> {"p", attrs, put_code_blocks(children, blocks)}
    end
  end

  defp put_code_blocks({tag, attrs, children}, blocks),
    do: {tag, attrs, put_code_blocks(children, blocks)}

  defp put_code_blocks(other, _), do: other

  # Removes what can't be printed, and all attributes except the few used later.
  defp clean(nodes, url) when is_list(nodes), do: Enum.flat_map(nodes, &clean(&1, url))
  defp clean(text, _) when is_binary(text), do: [text]
  defp clean({tag, _, _}, _) when tag in @drop, do: []

  defp clean({"pre", _, children}, _), do: [{"pre", [], [Html.raw_text(children)]}]

  defp clean({"img", _, _} = img, url) do
    case image_url(img, url) do
      nil -> []
      src -> [{"img", [{"src", src}, {"alt", Html.attr(img, "alt") || ""}], []}]
    end
  end

  defp clean({"a", _, children} = link, url) do
    # Heading anchors, such as a trailing "#", are noise on paper.
    if String.trim(Html.text(children)) in @anchor_marks and Html.find(children, ["img"]) == [],
      do: [],
      else: [{"a", href(link, url), clean(children, url)}]
  end

  defp clean({tag, _, children}, url), do: [{tag, [], clean(children, url)}]
  defp clean(_, _), do: []

  defp href(link, url) do
    case Url.resolve(Html.attr(link, "href"), url) do
      nil -> []
      href -> [{"href", href}]
    end
  end

  # Lazy-loaded images keep a stand-in in `src` and the real URL elsewhere.
  defp image_url(img, base) do
    [
      Html.attr(img, "data-src"),
      Html.attr(img, "data-lazy-src"),
      Html.attr(img, "src"),
      largest(Html.attr(img, "srcset") || Html.attr(img, "data-srcset"))
    ]
    |> Enum.find_value(&(is_binary(&1) and String.trim(&1) != "" and Url.resolve(&1, base)))
    |> Kernel.||(nil)
  end

  defp largest(nil), do: nil

  # Candidates are split on a comma and a space, because URLs may hold commas.
  defp largest(srcset) do
    srcset
    |> String.split(~r/,\s+/, trim: true)
    |> Enum.map(&String.split/1)
    |> Enum.reject(&(&1 == []))
    |> Enum.max_by(&width/1, fn -> [nil] end)
    |> hd()
  end

  defp width([_, size | _]) do
    case Float.parse(size) do
      {number, _} -> number
      :error -> 0
    end
  end

  defp width(_), do: 0

  @cut_off ~r/(\[(…|\.\.\.)\]|…|(read|view) (more|(the )?(full|whole|entire|rest)\b[^.]{0,40})|continue reading\b[^.]{0,80}|keep reading\b[^.]{0,80}|read on)\W*\z/iu
  @paywall ~r/(post|article|content|issue) is (only )?(for|available to) (paid|paying|premium|subscribers|members)|subscribe to (read|continue|keep reading|unlock)|free trial to (read|keep reading|continue)|already a (paid |paying )?(subscriber|member)\?/iu

  @doc "Whether the text stops short: an excerpt, or a paywall."
  def truncated?(text) do
    text = text |> String.split() |> Enum.join(" ")
    # "The post X appeared first on Y" is WordPress's footer, not article text.
    text = Regex.replace(~r/ ?The post .{1,300} appeared first on .{1,100}\z/u, text, "")

    String.slice(text, -160, 160) |> matches?(text, @cut_off) or
      String.slice(text, -600, 600) |> matches?(text, @paywall)
  end

  # String.slice returns "" when the text is shorter than the offset.
  defp matches?("", text, regex), do: text =~ regex
  defp matches?(tail, _, regex), do: tail =~ regex
end
