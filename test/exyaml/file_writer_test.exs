defmodule Exyaml.FileWriterTest do
  use ExUnit.Case
  import Bitwise

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    path = Path.join(tmp_dir, "test.yml")
    File.write!(path, "old: data\n")
    {:ok, path: path}
  end

  test "a failure keeps the file and leaves nothing behind", %{tmp_dir: dir, path: path} do
    # an open file monitors the process that opened it
    file_pids = fn -> self() |> Process.info(:monitored_by) |> elem(1) end

    # {1, 2} is not supported, so dumping it raises an error
    for dump <- [
          fn -> Exyaml.dump(path, {1, 2}) end,
          fn -> Exyaml.dump_all(path, ["new", {1, 2}]) end,
          fn -> Exyaml.dump_all(path, Stream.map([1, 0], &div(1, &1))) end
        ] do
      before = file_pids.()
      assert catch_error(dump.())
      assert File.read!(path) == "old: data\n"
      assert File.ls!(dir) == ["test.yml"]

      # a closed file may still be exiting, so wait for it to finish
      for pid <- file_pids.() -- before do
        ref = Process.monitor(pid)
        assert_receive {:DOWN, ^ref, _, _, _}, 1000, "#{inspect(pid)} is still open"
      end
    end
  end

  test "a throw or an exit in a stream keeps the file", %{tmp_dir: dir, path: path} do
    assert catch_throw(Exyaml.dump_all(path, Stream.map([1], fn _ -> throw(:stop) end))) == :stop
    assert catch_exit(Exyaml.dump_all(path, Stream.map([1], fn _ -> exit(:stop) end))) == :stop
    assert File.read!(path) == "old: data\n"
    assert File.ls!(dir) == ["test.yml"]
  end

  test "a failed dump does not create a new file", %{tmp_dir: dir} do
    assert catch_error(Exyaml.dump(Path.join(dir, "new.yml"), {1, 2}))
    assert File.ls!(dir) == ["test.yml"]
  end

  test "a successful dump leaves only the file", %{tmp_dir: dir, path: path} do
    assert Exyaml.dump(path, "new") == :ok
    assert Exyaml.dump(Path.join(dir, "new.yml"), "new") == :ok
    assert File.read!(path) == "new\n"
    assert Enum.sort(File.ls!(dir)) == ["new.yml", "test.yml"]
  end

  test "a stream can read the file that it replaces", %{path: path} do
    File.write!(path, "a\nb\n")
    inode = File.stat!(path).inode
    lines = path |> File.stream!() |> Stream.map(&String.trim/1)
    assert Exyaml.dump_all(path, lines) == :ok
    # replaced as a whole, not overwritten in place
    assert File.stat!(path).inode != inode
    assert File.read!(path) == "---\na\n---\nb\n"
  end

  test "permissions are kept, also while writing", %{tmp_dir: dir, path: path} do
    File.chmod!(path, 0o600)

    modes =
      Stream.map([1], fn _ ->
        for name <- File.ls!(dir), do: File.stat!(Path.join(dir, name)).mode &&& 0o777
      end)

    assert Exyaml.dump_all(path, modes) == :ok
    assert Exyaml.load(path) == [0o600, 0o600]
    assert (File.stat!(path).mode &&& 0o777) == 0o600
  end

  test "symbolic links are followed", %{tmp_dir: dir, path: path} do
    File.mkdir!(Path.join(dir, "links"))
    link = Path.join(dir, "links/link.yml")
    File.ln_s!("../test.yml", link)
    inode = File.stat!(path).inode

    assert Exyaml.dump(link, "new") == :ok
    assert File.read_link!(link) == "../test.yml"
    assert File.read!(path) == "new\n"
    # /dev/stdout is a link too: a process that has the file open must see the new content
    assert File.stat!(path).inode == inode

    assert catch_error(Exyaml.dump(link, {1, 2}))
    assert File.read!(path) == "new\n"
  end

  test "a link to a missing file creates the file", %{tmp_dir: dir} do
    link = Path.join(dir, "link.yml")
    File.ln_s!("new.yml", link)

    assert Exyaml.dump(link, "new") == :ok
    assert File.read_link!(link) == "new.yml"
    assert File.read!(Path.join(dir, "new.yml")) == "new\n"
  end

  test "hard links keep sharing the content", %{tmp_dir: dir, path: path} do
    other = Path.join(dir, "other.yml")
    File.ln!(path, other)

    assert Exyaml.dump(path, "new") == :ok
    assert File.read!(other) == "new\n"

    assert catch_error(Exyaml.dump(path, {1, 2}))
    assert File.read!(other) == "new\n"
  end

  test "a file in a read-only directory can be written", %{tmp_dir: dir} do
    sub = Path.join(dir, "sub")
    path = Path.join(sub, "test.yml")
    File.mkdir!(sub)
    File.write!(path, "old: data\n")
    File.chmod!(sub, 0o555)
    on_exit(fn -> File.chmod!(sub, 0o755) end)

    assert catch_error(Exyaml.dump(path, {1, 2}))
    assert File.read!(path) == "old: data\n"
    assert Exyaml.dump(path, "new") == :ok
    assert File.read!(path) == "new\n"
  end

  test "a read-only file is not replaced", %{path: path} do
    File.chmod!(path, 0o444)
    assert catch_error(Exyaml.dump(path, "new")) == {:badmatch, {:error, :eacces}}
    assert File.read!(path) == "old: data\n"
  end

  test "a write-only file can be written, also through a link", %{tmp_dir: dir, path: path} do
    link = Path.join(dir, "link.yml")
    File.ln_s!("test.yml", link)

    for target <- [path, link] do
      File.write!(path, "old: data\n")
      File.chmod!(path, 0o200)
      assert Exyaml.dump(target, "new") == :ok
      assert (File.stat!(path).mode &&& 0o777) == 0o200
      File.chmod!(path, 0o600)
      assert File.read!(path) == "new\n"
    end
  end

  test "a missing directory is reported before any data is processed", %{tmp_dir: dir} do
    stream = Stream.map([1], fn _ -> flunk("the stream was read") end)
    error = catch_error(Exyaml.dump_all(Path.join(dir, "missing/test.yml"), stream))
    assert error == {:badmatch, {:error, :enoent}}
  end

  test "the random numbers of the caller are not affected", %{path: path} do
    :rand.seed(:exsss, {1, 2, 3})
    expected = :rand.uniform()
    :rand.seed(:exsss, {1, 2, 3})
    assert Exyaml.dump(path, "new") == :ok
    assert :rand.uniform() == expected
  end

  test "a device is written directly" do
    assert Exyaml.dump("/dev/null", "new") == :ok
    assert File.stat!("/dev/null").type == :device
  end
end
