defmodule RemarkableFeed.FeedParser do
  @moduledoc "Parses RSS, Atom and JSON Feed into one shape."

  alias RemarkableFeed.{Html, Url}

  @type item :: %{
          title: String.t(),
          url: String.t(),
          author: String.t() | nil,
          published_on: Date.t() | nil,
          html: String.t()
        }

  @months ~w(jan feb mar apr may jun jul aug sep oct nov dec)

  @doc "Parses UTF-8 feed text. Items without a usable link are dropped."
  @spec parse(String.t(), String.t()) :: {:ok, [item]} | {:error, String.t()}
  def parse(text, feed_url) do
    case String.trim_leading(text) do
      "{" <> _ = json -> parse_json(json, feed_url)
      xml -> parse_xml(xml, feed_url)
    end
  end

  defp parse_json(json, feed_url) do
    case Jason.decode(json) do
      {:ok, %{"items" => items}} when is_list(items) ->
        {:ok, items |> Enum.map(&json_item(&1, feed_url)) |> Enum.filter(& &1.url)}

      _ ->
        {:error, "not a JSON Feed"}
    end
  end

  defp json_item(item, feed_url) do
    author = List.first(item["authors"] || []) || item["author"] || %{}

    %{
      title: title(item["title"] || ""),
      url: Url.resolve(item["url"] || item["id"], feed_url),
      author: blank_to_nil(author["name"]),
      published_on: parse_date(item["date_published"] || item["date_modified"] || ""),
      html: item["content_html"] || item["content_text"] || item["summary"] || ""
    }
  end

  defp parse_xml(xml, feed_url) do
    # The text is already UTF-8, and Saxy rejects declarations that say otherwise.
    xml = Regex.replace(~r/\A<\?xml.*?\?>/s, xml, "")

    with {:ok, {root, _, _} = tree} <- Saxy.SimpleForm.parse_string(xml),
         true <- root in ["rss", "feed", "rdf:RDF"] do
      items =
        for {_, _, children} <- items(tree),
            item = xml_item(children, feed_url),
            item.url,
            do: item

      {:ok, items}
    else
      false -> {:error, "not a feed"}
      {:error, %Saxy.ParseError{} = error} -> {:error, Exception.message(error)}
      {:error, reason} -> {:error, inspect(reason)}
    end
  end

  defp items({tag, _, _} = node) when tag in ["item", "entry"], do: [node]
  defp items({_, _, children}), do: Enum.flat_map(children, &items/1)
  defp items(_), do: []

  defp xml_item(children, feed_url) do
    %{
      title: children |> first_text(["title"]) |> title(),
      url: children |> link() |> Url.resolve(feed_url),
      author: author(children),
      published_on:
        children |> first_text(["pubDate", "published", "dc:date", "updated"]) |> parse_date(),
      html: longest_body(children)
    }
  end

  # Some feeds put the full text in `description` or `summary`, others put an
  # excerpt there and the full text in `content`. The longest one wins.
  defp longest_body(children) do
    for({tag, attrs, content} <- children, tag in body_tags(), do: body(attrs, content))
    |> Enum.max_by(&String.length/1, fn -> "" end)
  end

  defp body_tags, do: ["content:encoded", "content", "description", "summary"]

  defp body(attrs, content) do
    if List.keyfind(attrs, "type", 0) == {"type", "xhtml"},
      do: serialise(content),
      else: flatten(content)
  end

  defp link(children) do
    links =
      for {"link", attrs, content} <- children,
          attrs = Map.new(attrs),
          attrs["rel"] in [nil, "alternate"],
          href = attrs["href"] || blank_to_nil(flatten(content)),
          do: href

    List.first(links) || permalink(children)
  end

  defp permalink(children) do
    Enum.find_value(children, fn
      {tag, attrs, content} when tag in ["guid", "id"] ->
        id = String.trim(flatten(content))
        if {"isPermaLink", "false"} not in attrs and id =~ ~r/^https?:/, do: id

      _ ->
        nil
    end)
  end

  defp author(children) do
    Enum.find_value(["dc:creator", "author", "itunes:author"], fn tag ->
      Enum.find_value(children, fn
        {^tag, _, content} -> blank_to_nil(first_text(content, ["name"]) || flatten(content))
        _ -> nil
      end)
    end)
  end

  defp first_text(children, tags) do
    Enum.find_value(tags, fn tag ->
      Enum.find_value(children, fn
        {^tag, _, content} -> blank_to_nil(flatten(content))
        _ -> nil
      end)
    end)
  end

  defp flatten(content) do
    Enum.map_join(content, fn
      {_, _, children} -> flatten(children)
      {:cdata, text} -> text
      text when is_binary(text) -> text
      _ -> ""
    end)
  end

  @void ~w(area br col embed hr img input link source track wbr)

  defp serialise(content) do
    Enum.map_join(content, fn
      {:cdata, text} ->
        escape(text)

      {tag, attrs, children} ->
        tag = String.replace(tag, ~r/^.*:/, "")
        attrs = Enum.map_join(attrs, fn {k, v} -> ~s( #{k}="#{escape(v)}") end)
        close = if tag in @void, do: "", else: "</#{tag}>"
        "<#{tag}#{attrs}>#{serialise(children)}#{close}"

      text when is_binary(text) ->
        escape(text)

      _ ->
        ""
    end)
  end

  defp escape(text) do
    text
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
  end

  defp title(text) do
    case (text || "") |> Html.parse() |> Html.text() |> String.split() |> Enum.join(" ") do
      "" -> "Untitled"
      title -> title
    end
  end

  @doc "Reads the date from an RFC 822 or ISO 8601 string. Returns nil if there is none."
  def parse_date(nil), do: nil

  def parse_date(text) do
    cond do
      match = Regex.run(~r/(\d{4})-(\d\d)-(\d\d)/, text) ->
        [_, year, month, day] = match
        date(year, String.to_integer(month), day)

      match = Regex.run(~r/(\d{1,2})\s+([a-z]{3})[a-z]*\.?\s+(\d{4})/i, text) ->
        [_, day, month, year] = match
        index = Enum.find_index(@months, &(&1 == String.downcase(month)))
        index && date(year, index + 1, day)

      true ->
        nil
    end
  end

  defp date(year, month, day) do
    case Date.new(String.to_integer(year), month, String.to_integer(day)) do
      {:ok, date} -> date
      _ -> nil
    end
  end

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(text) do
    case String.trim(text) do
      "" -> nil
      text -> text
    end
  end
end
