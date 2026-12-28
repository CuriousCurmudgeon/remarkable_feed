defmodule RemarkableFeed.Renderer do
  @moduledoc "Typesets articles as a PDF sized for the reMarkable 2."

  alias RemarkableFeed.{Footnotes, Html, Images, Markup}

  @words_per_minute 230

  @preamble ~S"""
  #set page(
    width: 447pt, height: 596pt,
    margin: (left: 40pt, right: 100pt, top: 36pt, bottom: 40pt),
    footer: context text(size: 9pt)[
      #link(<contents>, box(inset: 6pt, stroke: .5pt)[Contents])
      #h(1fr) #counter(page).display()
    ],
  )
  #set text(font: "Libertinus Serif", size: 12.5pt, hyphenate: true)
  #set par(leading: .72em, spacing: 1.15em)
  #show raw.where(block: true): it => block(
    width: 100%, inset: 6pt, stroke: (left: 1pt), align(left, text(size: 8pt, it)))
  #show heading: set block(above: 1.4em, below: .8em)
  #show heading: set text(hyphenate: false)
  #let rule = line(length: 100%, stroke: .5pt)
  #let small(body) = text(size: 9.5pt, body)
  #let caption(body) = small(emph(body))
  #let picture(key, w, h) = align(center, layout(size => {
    let width = calc.min(size.width, w * .5pt, 400pt * w / h)
    image(read(key, encoding: none), width: width)
  }))
  #let grid-table(columns, ..cells) = text(
    size: 8pt, table(columns: columns, stroke: .4pt, align: left, ..cells))
  #show footnote.entry: set text(size: 9.5pt)
  #show footnote.entry: set par(leading: .6em, spacing: .8em)
  #let note(scope, id, n, body) = [#footnote(numbering: _ => n, body)#label(scope + "-note-" + id)]
  #let note-again(scope, id, n) = context {
    let first = label(scope + "-note-" + id)
    if query(first).len() == 1 { footnote(numbering: _ => n, first) } else { super(n) }
  }
  #let endnote-marker(scope, id, n, first) = {
    let target = label(scope + "-end-" + id)
    let marker = link(target)[#super(n)#small[ (p. #context counter(page).at(target).first())]]
    if first [#box(marker)#label(scope + "-back-" + id)] else { box(marker) }
  }
  #let endnotes-heading = heading(level: 3, outlined: false, bookmarked: false)[Longer notes]
  #let endnote(scope, id, n, body) = {
    let back = label(scope + "-back-" + id)
    let number = context if query(back).len() == 1 { link(back)[#n (p. #counter(page).at(back).first())] } else { n }
    [#block(small[#strong(number) #body])#label(scope + "-end-" + id)]
  }
  """

  @doc """
  Gets an entry ready to print: parses it, fetches its images, and typesets it
  alone, so an article that can't be typeset is found before the issue is made.
  """
  def prepare(entry) do
    tree =
      entry.article_html |> Html.parse() |> drop_repeated_title(entry.title) |> Footnotes.place()

    images = Images.fetch_all(tree)

    article = %{
      entry: entry,
      body: Markup.render(tree, images),
      assets: Enum.map(images, fn {_, picture} -> {picture.key, picture.data} end)
    }

    with {:ok, _} <- render([article], ~D[2000-01-01]), do: {:ok, article}
  end

  @doc "Typesets prepared articles as one PDF."
  @spec render([map], Date.t()) :: {:ok, binary} | {:error, String.t()}
  def render(articles, date) do
    indexed = Enum.with_index(articles)
    heading = Calendar.strftime(date, "%A, %-d %B %Y")

    source =
      IO.iodata_to_binary([
        "#set document(title: #{Markup.string("Daily, #{Date.to_iso8601(date)}")})\n",
        @preamble,
        "#heading(level: 1, outlined: false)[##{Markup.string(heading)}] <contents>\n",
        Enum.map(indexed, &contents_line/1),
        Enum.map(indexed, &article/1)
      ])

    assets = articles |> Enum.flat_map(& &1.assets) |> Enum.uniq_by(&elem(&1, 0))

    # `eex: false` matters: by default the library runs `<%= %>` as Elixir code.
    Typst.render_to_pdf(source, [], eex: false, assets: assets)
  end

  defp contents_line({%{entry: entry}, index}) do
    """
    #block(width: 100%, inset: (y: 7pt), stroke: (bottom: .4pt), link(<article-#{index}>)[
      #strong[##{Markup.string(entry.title)}] #linebreak()
      #small[##{Markup.string("#{entry.feed} · #{minutes(entry)} min")} #h(1fr) p. #context counter(page).at(<article-#{index}>).first()]])
    """
  end

  defp article({%{entry: entry, body: body}, index}) do
    published = entry.published_on && Calendar.strftime(entry.published_on, "%-d %B %Y")
    byline = [entry.feed, entry.author, published] |> Enum.filter(& &1) |> Enum.uniq()

    """

    #pagebreak(weak: true)
    #heading(level: 1)[##{Markup.string(entry.title)}] <article-#{index}>
    #small[##{byline |> Enum.join(" · ") |> Markup.string()}]

    #let scope = "article-#{index}"
    #{body}

    #rule
    #small[#link(#{Markup.string(entry.url)})[##{entry.url |> Markup.breakable() |> Markup.string()}]]
    #page[#small[Notes: ##{Markup.string(entry.title)}]]
    """
  end

  defp minutes(entry), do: max(1, round(entry.word_count / @words_per_minute))

  # Many pages open with their own title, which the issue already prints.
  defp drop_repeated_title(tree, title) do
    case Html.find(tree, ["h1", "h2"]) do
      [first | _] -> if same?(first, title), do: delete_first(tree, first), else: tree
      [] -> tree
    end
  end

  defp same?(heading, title), do: squash(Html.text([heading])) == squash(title)
  defp squash(text), do: text |> String.downcase() |> String.replace(~r/[^\p{L}\p{N}]+/u, "")

  defp delete_first(tree, node) do
    {tree, _} = delete(tree, node, false)
    tree
  end

  defp delete(nodes, node, done) do
    {nodes, done} =
      Enum.flat_map_reduce(nodes, done, fn
        ^node, false ->
          {[], true}

        {tag, attrs, children}, false ->
          {children, done} = delete(children, node, false)
          {[{tag, attrs, children}], done}

        other, done ->
          {[other], done}
      end)

    {nodes, done}
  end
end
