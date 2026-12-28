defmodule RemarkableFeed.Uploader do
  @moduledoc "Puts a PDF on the tablet. Must never overwrite or delete anything there."

  @doc "Uploads `pdf_path` into `remote_dir`. A file already there counts as success."
  @callback upload(pdf_path :: String.t(), remote_dir :: String.t()) :: :ok | {:error, String.t()}
end
