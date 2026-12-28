defmodule RemarkableFeed.Markup do
  @moduledoc """
  Turns an HTML tree into Typst markup.

  Article text only ever appears inside escaped string literals (`#"..."`), so
  nothing an article contains can act as Typst code.
  """

  alias RemarkableFeed.Html

  @skip ~w(script style svg iframe button form noscript video audio nav)
  @blocks ~w(p div section article main aside header footer figure dl dt details summary address)

  @doc "An escaped Typst string literal, quotes included."
  def string(text) do
    text =
      text
      |> String.replace(~r/[\x00-\x08\x0B-\x1F\x7F]/, "")
      |> String.replace("\\", "\\\\")
      |> String.replace("\"", "\\\"")

    ~s("#{text}")
  end

  @doc "Converts nodes to markup. `images` maps an `img` URL to its picture."
  def render(nodes, images \\ %{})

  def render(nodes, images) when is_list(nodes), do: Enum.map_join(nodes, &render(&1, images))
  def render(text, _) when is_binary(text), do: inline_text(text)

  def render({tag, _, _}, _) when tag in @skip, do: ""
  def render({"br", _, _}, _), do: "#linebreak()"
  def render({"hr", _, _}, _), do: block("#rule")

  def render({"img", _, _} = img, images) do
    case images[Html.attr(img, "src")] do
      nil -> missing_image(Html.attr(img, "alt"))
      %{key: key, width: w, height: h} -> block("#picture(#{string(key)}, #{w}, #{h})")
    end
  end

  def render({"pre", _, children}, _) do
    case children |> Html.raw_text() |> String.trim_trailing() |> trim_blank_lines() do
      "" -> ""
      code -> block("#raw(block: true, #{string(code)})")
    end
  end

  def render({tag, _, children}, _) when tag in ~w(code kbd samp tt),
    do: "#raw(#{children |> Html.raw_text() |> collapse() |> breakable() |> string()})"

  def render({tag, _, c}, im) when tag in ~w(strong b), do: wrap("strong", c, im)
  def render({tag, _, c}, im) when tag in ~w(em i cite dfn var), do: wrap("emph", c, im)

  def render({"sup", _, c}, im) do
    # A footnote marker is raised already.
    if Enum.any?(c, &note_marker?/1), do: render(c, im), else: wrap("super", c, im)
  end

  def render({"sub", _, c}, im), do: wrap("sub", c, im)
  def render({tag, _, c}, im) when tag in ~w(del s strike), do: wrap("strike", c, im)

  def render({<<"h", n>>, _, children}, images) when n in ?1..?6 do
    level = (n - ?0) |> max(2) |> min(4)

    case render(children, images) |> String.trim() do
      "" -> ""
      body -> block("#heading(level: #{level}, outlined: false, bookmarked: false)[#{body}]")
    end
  end

  def render({"blockquote", _, c}, im), do: block(wrap("quote(block: true)", c, im))
  def render({"figcaption", _, c}, im), do: block(wrap("caption", c, im))
  def render({"dd", _, c}, im), do: block(wrap("pad(left: 1em)", c, im))

  def render({tag, _, children}, images) when tag in ~w(ul ol) do
    items = for {"li", _, item} <- children, do: "[#{render(item, images)}]"
    function = if tag == "ul", do: "list", else: "enum"
    if items == [], do: "", else: block("##{function}(#{Enum.join(items, ", ")})")
  end

  def render({"table", _, children}, images) do
    rows =
      for {_, _, cells} <- Html.find(children, ["tr"]),
          do: for({_, _, cell} <- Html.find(cells, ["td", "th"]), do: "[#{render(cell, images)}]")

    case rows |> Enum.map(&length/1) |> Enum.max(fn -> 0 end) do
      0 ->
        ""

      # A one-column table is a layout trick, not data.
      1 ->
        rows |> List.flatten() |> Enum.map_join(&block("#block" <> &1))

      columns ->
        cells = Enum.flat_map(rows, &(&1 ++ List.duplicate("[]", columns - length(&1))))
        block("#grid-table(#{columns}, #{Enum.join(cells, ", ")})")
    end
  end

  # These come from `RemarkableFeed.Footnotes.place/1`. `scope` is a Typst
  # variable that keeps the notes of one article apart from another's.
  def render({:footnote, _, children} = note, images),
    do: "#note(#{note_args(note)})[#{children |> render(images) |> String.trim()}]"

  def render({:footnote_again, _, _} = note, _), do: "#note-again(#{note_args(note)})"

  def render({:endnote_marker, _, _} = note, _),
    do: "#endnote-marker(#{note_args(note)}, #{Html.attr(note, "first")})"

  def render({:endnotes, _, notes}, images),
    do: block("#endnotes-heading\n\n" <> render(notes, images))

  def render({:endnote, _, children} = note, images),
    do: block("#endnote(#{note_args(note)})[#{children |> render(images) |> String.trim()}]")

  def render({tag, _, children}, images) when tag in @blocks, do: block(render(children, images))
  def render({_, _, children}, images), do: render(children, images)
  def render(_, _), do: ""

  defp note_args(note),
    do: "scope, #{string(Html.attr(note, "id"))}, #{string(Html.attr(note, "label"))}"

  defp note_marker?({tag, _, _}) when tag in [:footnote, :footnote_again, :endnote_marker],
    do: true

  defp note_marker?({_, _, children}), do: Enum.any?(children, &note_marker?/1)
  defp note_marker?(_), do: false

  defp block(body), do: "\n\n#{body}\n\n"

  defp wrap(function, children, images) do
    case render(children, images) do
      "" -> ""
      body -> "##{function}[#{body}]"
    end
  end

  defp missing_image(alt) when alt in [nil, ""], do: ""
  defp missing_image(alt), do: "#caption[##{string("[Image: #{collapse(alt)}]")}]"

  # Spaces at the edges stay outside the literal, where Typst merges them.
  defp inline_text(text) do
    case collapse(text) do
      "" ->
        ""

      " " ->
        " "

      text ->
        lead = if String.starts_with?(text, " "), do: " ", else: ""
        trail = if String.ends_with?(text, " "), do: " ", else: ""
        lead <> "#" <> (text |> String.trim(" ") |> breakable() |> string()) <> trail
    end
  end

  # Non-breaking spaces are kept, so only ASCII whitespace is merged.
  defp collapse(text), do: String.replace(text, ~r/[ \t\r\n\f]+/, " ")

  defp trim_blank_lines(code), do: String.replace(code, ~r/\A(?:[ \t]*\n)+/, "")

  @doc "Lets long unbroken words, mostly URLs, wrap: adds zero-width spaces."
  def breakable(text) do
    Regex.replace(~r/[^\s]{30,}/u, text, fn word ->
      word
      |> String.replace(~r{([/\-_.?&=,:;()])(?=.)}u, "\\1\u200B")
      |> String.replace(~r/([^\x{200B}]{30})(?=[^\x{200B}])/u, "\\1\u200B")
    end)
  end
end
