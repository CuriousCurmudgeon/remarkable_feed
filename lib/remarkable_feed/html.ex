defmodule RemarkableFeed.Html do
  @moduledoc """
  Helpers over LazyHTML trees.

  LazyHTML is used instead of Floki's default parser because that one drops
  the newlines in highlighted `<pre>` blocks.
  """

  @block ~w(p div br li tr td th pre blockquote section article figure figcaption dt dd hr
            h1 h2 h3 h4 h5 h6 ul ol table)
  @invisible ~w(script style template noscript svg)

  def parse(html), do: html |> LazyHTML.from_fragment() |> LazyHTML.to_tree()

  def serialise(tree), do: tree |> List.wrap() |> LazyHTML.from_tree() |> LazyHTML.to_html()

  @doc "Readable text. Block elements are separated by a space so words don't run together."
  def text(nodes) when is_list(nodes), do: Enum.map_join(nodes, &text/1)
  def text(text) when is_binary(text), do: text
  def text({tag, _, _}) when tag in @invisible, do: ""
  def text({tag, _, children}) when tag in @block, do: " " <> text(children) <> " "
  def text({_, _, children}), do: text(children)
  def text(_), do: ""

  @doc "Text exactly as written, for code blocks."
  def raw_text(nodes) when is_list(nodes), do: Enum.map_join(nodes, &raw_text/1)
  def raw_text(text) when is_binary(text), do: text
  def raw_text({"br", _, _}), do: "\n"
  def raw_text({_, _, children}), do: raw_text(children)
  def raw_text(_), do: ""

  def word_count(nodes), do: nodes |> text() |> String.split() |> length()

  @doc "All elements with one of `tags`, outermost only."
  def find(nodes, tags) when is_list(nodes), do: Enum.flat_map(nodes, &find(&1, tags))

  def find({tag, _, children} = node, tags),
    do: if(tag in tags, do: [node], else: find(children, tags))

  def find(_, _), do: []

  def attr({_, attrs, _}, name) do
    case List.keyfind(attrs, name, 0) do
      {_, value} -> value
      nil -> nil
    end
  end
end
