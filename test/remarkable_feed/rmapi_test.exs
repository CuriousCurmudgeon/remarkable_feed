defmodule RemarkableFeed.Uploader.RmapiTest do
  use ExUnit.Case

  alias RemarkableFeed.Uploader.Rmapi

  # A stand-in `rmapi` that records its arguments.
  defp fake_rmapi(put_script) do
    dir = Path.join(System.tmp_dir!(), "rmapi-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    path = Path.join(dir, "rmapi")
    log = Path.join(dir, "log")

    File.write!(path, """
    #!/bin/sh
    echo "$@" >> #{log}
    [ "$2" = put ] || exit 0
    #{put_script}
    """)

    File.chmod!(path, 0o755)
    Application.put_env(:remarkable_feed, :rmapi, path)

    on_exit(fn ->
      Application.delete_env(:remarkable_feed, :rmapi)
      File.rm_rf!(dir)
    end)

    log
  end

  test "makes the folder, then puts the file with no overwrite flags" do
    log = fake_rmapi("exit 0")
    assert Rmapi.upload("/x/2026-12-28.pdf", "/Daily") == :ok
    assert File.read!(log) == "-ni mkdir /Daily\n-ni put /x/2026-12-28.pdf /Daily\n"
  end

  test "a document that is already there counts as uploaded" do
    fake_rmapi(~s|echo "Error:  entry already exists (use --force to recreate)" >&2; exit 1|)
    assert Rmapi.upload("/x/a.pdf", "/Daily") == :ok
  end

  test "other failures are reported, as is a missing rmapi" do
    fake_rmapi("echo boom; exit 1")
    assert {:error, reason} = Rmapi.upload("/x/a.pdf", "/Daily")
    assert reason =~ "boom"

    Application.put_env(:remarkable_feed, :rmapi, "/nonexistent/rmapi")
    assert {:error, reason} = Rmapi.upload("/x/a.pdf", "/Daily")
    assert reason =~ "not installed"
  end
end
