defmodule RemarkableFeed.Http do
  @moduledoc "GET requests with short timeouts. Bodies come back undecoded."

  @spec get(String.t()) :: {:ok, Req.Response.t()} | {:error, String.t()}
  def get(url) do
    [
      url: url,
      decode_body: false,
      retry: false,
      receive_timeout: 15_000,
      connect_options: [timeout: 8_000],
      headers: [user_agent: "Mozilla/5.0 (X11; Linux x86_64) feed reader"]
    ]
    |> Keyword.merge(Application.get_env(:remarkable_feed, :req_options, []))
    |> Req.get()
    |> case do
      {:ok, %{status: 200} = response} -> {:ok, response}
      {:ok, %{status: status}} -> {:error, "HTTP #{status}"}
      {:error, error} -> {:error, Exception.message(error)}
    end
  rescue
    # Malformed URLs from feeds raise rather than return an error.
    error -> {:error, Exception.message(error)}
  end

  @doc "The response body as UTF-8 text."
  def text(%Req.Response{} = response) do
    content_type = response |> Req.Response.get_header("content-type") |> List.first("")
    RemarkableFeed.Encoding.to_utf8(response.body, content_type)
  end
end
