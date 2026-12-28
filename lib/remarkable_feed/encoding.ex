defmodule RemarkableFeed.Encoding do
  @moduledoc "Converts feed and page bodies to UTF-8."

  # Where windows-1252 differs from ISO-8859-1. Browsers treat both labels as
  # windows-1252, so we do too.
  @cp1252 %{
    0x80 => "€",
    0x82 => "‚",
    0x83 => "ƒ",
    0x84 => "„",
    0x85 => "…",
    0x86 => "†",
    0x87 => "‡",
    0x88 => "ˆ",
    0x89 => "‰",
    0x8A => "Š",
    0x8B => "‹",
    0x8C => "Œ",
    0x8E => "Ž",
    0x91 => "‘",
    0x92 => "’",
    0x93 => "“",
    0x94 => "”",
    0x95 => "•",
    0x96 => "–",
    0x97 => "—",
    0x98 => "˜",
    0x99 => "™",
    0x9A => "š",
    0x9B => "›",
    0x9C => "œ",
    0x9E => "ž",
    0x9F => "Ÿ"
  }

  @doc """
  Valid UTF-8 is trusted over any label. UTF-16 is recognised by its byte
  order mark. Everything else is read as windows-1252, except bodies labelled
  UTF-8, where only the broken bytes are replaced.
  """
  def to_utf8(body, content_type \\ "")

  def to_utf8(<<0xEF, 0xBB, 0xBF, rest::binary>>, type), do: to_utf8(rest, type)
  def to_utf8(<<0xFE, 0xFF, rest::binary>>, _), do: utf16(rest, :big)
  def to_utf8(<<0xFF, 0xFE, rest::binary>>, _), do: utf16(rest, :little)

  def to_utf8(body, content_type) do
    cond do
      String.valid?(body) -> body
      label(body, content_type) == "utf-8" -> String.replace_invalid(body)
      true -> for <<byte <- body>>, into: "", do: Map.get(@cp1252, byte, <<byte::utf8>>)
    end
  end

  defp utf16(body, endian) do
    case :unicode.characters_to_binary(body, {:utf16, endian}) do
      text when is_binary(text) -> text
      {_, text, _} -> text
    end
  end

  defp label(body, content_type) do
    head = binary_part(body, 0, min(byte_size(body), 1024))

    Enum.find_value([content_type, head], fn source ->
      case Regex.run(~r/(?:charset|encoding)\s*=\s*["']?([\w-]+)/i, source) do
        [_, label] -> String.downcase(label)
        nil -> nil
      end
    end)
  end
end
