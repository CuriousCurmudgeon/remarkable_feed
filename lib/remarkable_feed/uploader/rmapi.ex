defmodule RemarkableFeed.Uploader.Rmapi do
  @moduledoc """
  Uploads with the `rmapi` command (ddvk fork, v0.0.35 or later).

  Only `mkdir` and a plain `put` are ever run. `put` refuses to replace an
  existing document unless given `--force` or `--content-only`; both can destroy
  handwritten notes and must never be added here.
  """
  @behaviour RemarkableFeed.Uploader

  @impl true
  def upload(pdf_path, remote_dir) do
    # `mkdir` succeeds when the folder already exists.
    with {:ok, _} <- rmapi(["mkdir", remote_dir]) do
      case rmapi(["put", pdf_path, remote_dir]) do
        {:ok, _} -> :ok
        {:error, output} -> if output =~ "entry already exists", do: :ok, else: {:error, output}
      end
    end
  end

  # `-ni` makes an unpaired rmapi fail instead of waiting for a code.
  defp rmapi(args) do
    command = Application.get_env(:remarkable_feed, :rmapi, "rmapi")

    if System.find_executable(command) do
      case System.cmd("timeout", ["180", command, "-ni" | args], stderr_to_stdout: true) do
        {output, 0} ->
          {:ok, output}

        {_, 124} ->
          {:error, "rmapi #{hd(args)} timed out"}

        {output, status} ->
          {:error, "rmapi #{hd(args)} failed (#{status}): #{String.trim(output)}"}
      end
    else
      {:error, "rmapi is not installed; see README.md"}
    end
  end
end
