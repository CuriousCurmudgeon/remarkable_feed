defmodule RemarkableFeed.Url do
  @moduledoc "Resolving and comparing URLs."

  @doc "Resolves `url` against `base`. Returns nil unless the result is http(s)."
  def resolve(url, base) when is_binary(url) do
    # Spaces are common in hand-written links and URI rejects them.
    url = url |> String.trim() |> String.replace(" ", "%20")

    case URI.merge(base, url) do
      %URI{scheme: scheme, host: host} = uri
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        URI.to_string(uri)

      _ ->
        nil
    end
  rescue
    _ -> nil
  end

  def resolve(_, _), do: nil

  @doc """
  A key that is equal for URLs that lead to the same article: ignores scheme,
  `www.`, fragment, trailing slash and tracking parameters.
  """
  def key(url) do
    uri = URI.parse(url)
    host = (uri.host || "") |> String.downcase() |> String.replace_prefix("www.", "")

    query =
      (uri.query || "")
      |> String.split("&", trim: true)
      |> Enum.reject(&String.match?(&1, ~r/^(utm_\w+|fbclid|gclid|ref|source)=/i))
      |> Enum.sort()
      |> Enum.join("&")

    path = String.trim_trailing(uri.path || "", "/")
    host <> path <> if(query == "", do: "", else: "?" <> query)
  end
end
