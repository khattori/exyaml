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

  test "permissions changed while writing are kept", %{path: path} do
    File.chmod!(path, 0o644)
    assert Exyaml.dump_all(path, Stream.map([1], fn _ -> File.chmod!(path, 0o600) end)) == :ok
    assert (File.stat!(path).mode &&& 0o777) == 0o600
    assert Exyaml.load(path) == "ok"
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

  test "a missing file behind a link is written in its own directory", %{tmp_dir: dir} do
    # so that it can be renamed, and a failure cannot leave an incomplete file
    File.mkdir_p!(Path.join(dir, "real/sub"))
    File.ln_s!("real/sub", Path.join(dir, "sub"))
    File.ln_s!("../new.yml", Path.join(dir, "real/sub/second.yml"))
    link = Path.join(dir, "link.yml")
    File.ln_s!("sub/second.yml", link)

    names = Stream.map([1], fn _ -> File.ls!(Path.join(dir, "real")) -- ["sub"] end)
    assert Exyaml.dump_all(link, names) == :ok
    assert [".exyaml-" <> _] = Exyaml.load(link)
    assert File.read_link!(link) == "sub/second.yml"
    assert Enum.sort(File.ls!(Path.join(dir, "real"))) == ["new.yml", "sub"]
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
    error = assert_raise File.Error, fn -> Exyaml.dump(path, "new") end
    assert %File.Error{action: "open", path: ^path, reason: :eacces} = error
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

  test "a write-only file that cannot be opened is not damaged", %{tmp_dir: dir, path: path} do
    File.chmod!(path, 0o200)
    stream = Stream.map([1], fn _ -> File.chmod!(path, 0o000) end)

    error = assert_raise File.Error, fn -> Exyaml.dump_all(path, stream) end
    assert %File.Error{action: "write to", path: ^path, reason: :eacces} = error
    assert File.ls!(dir) == ["test.yml"]
    File.chmod!(path, 0o600)
    assert File.read!(path) == "old: data\n"
  end

  # The groups of the user other than the one that new files get
  @other_group (if System.find_executable("id") do
                  {groups, 0} = System.cmd("id", ["-G"])
                  {main_group, 0} = System.cmd("id", ["-g"])
                  List.first(String.split(groups) -- String.split(main_group))
                end)

  @tag skip: @other_group == nil and "needs a user with a second group"
  test "the output is private if the group cannot be kept", %{tmp_dir: dir, path: path} do
    group = String.to_integer(@other_group)
    File.chgrp!(path, group)
    File.chmod!(path, 0o640)

    modes =
      Stream.map([1], fn _ ->
        for ".exyaml-" <> _ = name <- File.ls!(dir),
            do: File.stat!(Path.join(dir, name)).mode &&& 0o777
      end)

    assert Exyaml.dump_all(path, modes) == :ok
    assert Exyaml.load(path) == [0o600]
    stat = File.stat!(path)
    assert {stat.gid, stat.mode &&& 0o777} == {group, 0o640}
  end

  test "the output is private while writing, also in the system directory", %{tmp_dir: dir} do
    sub = Path.join(dir, "sub")
    path = Path.join(sub, "test.yml")
    File.mkdir!(sub)
    File.write!(path, "old: data\n")
    File.chmod!(path, 0o644)
    before = tmp_files(System.tmp_dir!())

    # In the directory of the file, and in the system directory if that is not possible
    modes =
      Stream.map([1], fn _ ->
        for tmp <- tmp_files(sub) ++ (tmp_files(System.tmp_dir!()) -- before),
            do: File.stat!(tmp).mode &&& 0o777
      end)

    assert Exyaml.dump_all(path, modes) == :ok
    assert Exyaml.load(path) == [0o600]
    File.chmod!(sub, 0o500)
    on_exit(fn -> File.chmod!(sub, 0o700) end)
    assert Exyaml.dump_all(path, modes) == :ok
    assert Exyaml.load(path) == [0o600]
    assert (File.stat!(path).mode &&& 0o777) == 0o644
  end

  defp tmp_files(dir), do: Path.wildcard(Path.join(dir, ".exyaml-*.tmp"), match_dot: true)

  test "a file deleted while writing gets its permissions back", %{tmp_dir: dir, path: path} do
    link = Path.join(dir, "link.yml")
    File.ln_s!("test.yml", link)

    for target <- [path, link] do
      File.write!(path, "old: data\n")
      File.chmod!(path, 0o600)

      stream =
        Stream.map(["new"], fn data ->
          File.rm!(path)
          data
        end)

      assert Exyaml.dump_all(target, stream) == :ok
      assert Exyaml.load(path) == "new"
      assert (File.stat!(path).mode &&& 0o777) == 0o600
      assert File.read_link!(link) == "test.yml"
    end
  end

  test "a missing directory is reported before any data is processed", %{tmp_dir: dir} do
    stream = Stream.map([1], fn _ -> flunk("the stream was read") end)
    path = Path.join(dir, "missing/test.yml")
    link = Path.join(dir, "link.yml")
    File.ln_s!(path, link)

    # the error names the path that was given, not the target of the link
    for path <- [path, link] do
      error = assert_raise File.Error, fn -> Exyaml.dump_all(path, stream) end
      assert %File.Error{action: "open", path: ^path, reason: :enoent} = error
      assert Exception.message(error) =~ path
    end
  end

  test "a path that cannot be a file raises a File.Error", %{tmp_dir: dir} do
    sub = Path.join(dir, "sub")
    File.mkdir!(sub)
    File.chmod!(sub, 0o555)
    on_exit(fn -> File.chmod!(sub, 0o755) end)
    new = Path.join(sub, "new.yml")

    for {path, reason} <- [{dir, :eisdir}, {new, :eacces}],
        dump <- [&Exyaml.dump/2, &Exyaml.dump_all/2] do
      error = assert_raise File.Error, fn -> dump.(path, ["new"]) end
      assert %File.Error{action: "open", path: ^path, reason: ^reason} = error
    end
  end

  test "an empty path is reported before any data is processed" do
    stream = Stream.map([1], fn _ -> flunk("the stream was read") end)
    error = assert_raise File.Error, fn -> Exyaml.dump_all("", stream) end
    assert %File.Error{action: "open", path: "", reason: :enoent} = error
  end

  test "a missing temporary file is not blamed on the file", %{tmp_dir: dir} do
    sub = Path.join(dir, "sub")
    path = Path.join(sub, "test.yml")
    File.mkdir!(sub)
    File.write!(path, "old: data\n")
    File.chmod!(sub, 0o555)

    # files cannot be created in a directory without the permission to enter it
    system_dir = Path.join(dir, "system")
    File.mkdir!(system_dir)
    File.chmod!(system_dir, 0o600)
    old = System.get_env("TMPDIR")
    System.put_env("TMPDIR", system_dir)

    on_exit(fn ->
      if old, do: System.put_env("TMPDIR", old), else: System.delete_env("TMPDIR")
      File.chmod!(sub, 0o755)
      File.chmod!(system_dir, 0o755)
    end)

    error = assert_raise File.Error, fn -> Exyaml.dump(path, "new") end
    action = "create a temporary file in #{inspect(system_dir)} for"
    assert Exception.message(error) == "could not #{action} #{inspect(path)}: permission denied"
    assert File.read!(path) == "old: data\n"
  end

  test "a temporary file that cannot be opened raises a File.Error", %{tmp_dir: dir} do
    # the umask can only be set for a separate Erlang VM
    path = Path.join(dir, "new.yml")
    code_paths = Enum.flat_map(:code.get_path(), &["-pa", to_string(&1)])

    code = ~S"""
    try do
      Exyaml.dump(hd(System.argv()), "new")
    rescue
      error in File.Error -> IO.puts(Exception.message(error))
    end
    """

    args = ["-c", ~s(umask 0777; exec elixir "$@"), "sh" | code_paths] ++ ["-e", code, path]
    {output, 0} = System.cmd("sh", args, stderr_to_stdout: true)

    action = "create a temporary file in #{inspect(dir)} for"
    assert output =~ "could not #{action} #{inspect(path)}: permission denied"
    assert File.ls!(dir) == ["test.yml"]
  end

  test "the random numbers of the caller are not affected", %{path: path} do
    :rand.seed(:exsss, {1, 2, 3})
    expected = :rand.uniform()
    :rand.seed(:exsss, {1, 2, 3})
    assert Exyaml.dump(path, "new") == :ok
    assert :rand.uniform() == expected
  end

  describe "when the output cannot be copied over the file" do
    # The copy is used here because the file has a symbolic link or a hard link
    setup %{tmp_dir: dir} do
      link = Path.join(dir, "link.yml")
      File.ln_s!("test.yml", link)
      {:ok, link: link}
    end

    @describetag skip: System.find_executable("prlimit") == nil and "needs prlimit (Linux)"

    test "a larger output keeps the file", %{tmp_dir: dir, path: path, link: link} do
      hard_link = Path.join(dir, "hard.yml")
      File.ln!(path, hard_link)

      for target <- [link, path, hard_link] do
        message = "could not write to #{inspect(target)}: file too large"
        assert dump_with_limit(target, 7000, 5000) =~ message
        assert File.read!(path) == "old: data\n"
        assert Enum.sort(File.ls!(dir)) == ["hard.yml", "link.yml", "test.yml"]
      end
    end

    test "the output is left if the file is damaged", %{tmp_dir: dir, path: path, link: link} do
      File.write!(path, String.duplicate("o", 9000))
      message = dump_with_limit(link, 7000, 5000)

      assert [tmp] = File.ls!(dir) -- ["link.yml", "test.yml"]
      assert message =~ inspect(Path.join(dir, tmp))
      assert message =~ inspect(link)
      assert File.read!(Path.join(dir, tmp)) == "---\n#{String.duplicate("x", 7000)}\n"
    end

    test "the output is left if a write-only file is damaged", context do
      %{tmp_dir: dir, path: path, link: link} = context
      File.chmod!(path, 0o200)
      message = dump_with_limit(link, 7000, 5000)

      assert [tmp] = File.ls!(dir) -- ["link.yml", "test.yml"]
      assert message =~ inspect(Path.join(dir, tmp))
      assert File.read!(Path.join(dir, tmp)) == "---\n#{String.duplicate("x", 7000)}\n"
    end

    test "a missing file whose name is not UTF-8 is not copied either", %{tmp_dir: dir} do
      link = Path.join(dir, "raw.yml")
      :ok = :file.make_symlink("new\xFF", link)
      # Tools that go through all files of the project, such as the ones for caches in the CI,
      # can fail on such names
      on_exit(fn ->
        :file.delete(Path.join(dir, "new\xFF"))
        File.rm!(link)
      end)

      # there is nothing left to fail once the output has been written
      assert dump_with_limit(link, 7000, 5000) =~ "no error"
      assert File.stat!(link).size == 7005
    end

    # A full disk is simulated by a limit on the size of files, which is set when all data
    # has been written to the temporary file. It needs a separate Erlang VM that ignores the
    # signal sent at the limit, because the signal would stop the VM.
    defp dump_with_limit(path, size, limit) do
      code = ~S"""
      [path, size, limit] = System.argv()
      data = String.duplicate("x", String.to_integer(size))

      next = fn
        [] -> {:halt, []}
        data -> {data, []}
      end

      set_limit = fn _ ->
        {_, 0} = System.cmd("prlimit", ["--pid", System.pid(), "--fsize=#{limit}:"])
      end

      try do
        Exyaml.dump_all(path, Stream.resource(fn -> [data] end, next, set_limit))
        IO.puts("no error")
      rescue
        error -> IO.puts(Exception.message(error))
      end
      """

      code_paths = Enum.flat_map(:code.get_path(), &["-pa", to_string(&1)])
      args = code_paths ++ ["-e", code, path, to_string(size), to_string(limit)]
      command = ~s(trap "" XFSZ; exec elixir "$@")
      {output, 0} = System.cmd("sh", ["-c", command, "sh" | args], stderr_to_stdout: true)
      output
    end
  end

  test "copying over the file works for all sizes", %{tmp_dir: dir, path: path} do
    link = Path.join(dir, "link.yml")
    File.ln_s!("test.yml", link)
    inode = File.stat!(path).inode

    for old <- [0, 1, 99, 100, 101, 200_000], new <- [0, 1, 96, 97, 98, 200_000] do
      File.write!(path, String.duplicate("o", old))
      assert Exyaml.dump(link, String.duplicate("x", new)) == :ok
      assert Exyaml.load(path) == String.duplicate("x", new)
      assert File.stat!(path).size == byte_size(Exyaml.dumps(String.duplicate("x", new)))
      assert File.stat!(path).inode == inode
    end
  end

  describe "the standard output or error that is redirected to a file" do
    for {fd, device, name} <- [{1, ":stdio", "stdout"}, {2, ":stderr", "stderr"}],
        locale <- ["C.UTF-8", "C"] do
      test "is continued for #{name} with LC_ALL=#{locale}", %{tmp_dir: dir} do
        # longer than one chunk, with characters of different sizes at the borders
        long = String.duplicate("aé日😀", 50_000)
        link = Path.join(dir, "link")
        File.ln_s!("/dev/#{unquote(name)}", link)

        code = """
        [link] = System.argv()
        long = String.duplicate("a\\u00e9\\u65e5\\u{1f600}", 50_000)
        IO.puts(#{unquote(device)}, "before")
        for path <- ["/dev/#{unquote(name)}", "/dev/fd/#{unquote(fd)}", link] do
          :ok = Exyaml.dump(path, long)
          :ok = Exyaml.dump_all(path, ["\\u00e9", "b"])
          :ok = Exyaml.dump_all(path, [])
          # nothing is written if dumping fails
          try do
            Exyaml.dump_all(path, ["lost", {1, 2}])
          rescue
            FunctionClauseError -> IO.puts(#{unquote(device)}, "failed")
          end
        end
        IO.puts(#{unquote(device)}, "after")
        """

        written = String.duplicate(long <> "\n---\né\n---\nb\nfailed\n", 3)
        expected = "before\n" <> written <> "after\n"

        for {redirect, old} <- [{">", ""}, {">>", "old\n"}] do
          out = Path.join(dir, "out.yml")
          File.write!(out, "old\n")
          tmp = Path.join(dir, "tmp")
          File.mkdir_p!(tmp)

          command = "out=$1; shift; exec \"$@\" #{unquote(fd)}#{redirect}\"$out\""
          code_paths = Enum.flat_map(:code.get_path(), &["-pa", to_string(&1)])
          args = ["-c", command, "sh", out, "elixir" | code_paths] ++ ["-e", code, link]
          env = [{"LC_ALL", unquote(locale)}, {"TMPDIR", tmp}]
          {_, 0} = System.cmd("sh", args, env: env, stderr_to_stdout: true)

          # Elixir warns on the standard error about a locale that is not UTF-8
          content = File.read!(out)
          assert String.starts_with?(content, old)
          assert [_, rest] = String.split(content, "before\n", parts: 2)
          assert "before\n" <> rest == expected
          assert File.ls!(tmp) == []
        end
      end
    end

    test "does not mix the output of several processes", %{tmp_dir: dir} do
      code = ~S"""
      1..4
      |> Enum.map(fn i ->
        data = List.duplicate(String.duplicate("#{i}x", 25), 20_000)
        Task.async(fn -> Exyaml.dump("/dev/stdout", data) end)
      end)
      |> Task.await_many(60_000)
      """

      lines = dir |> run_redirected("", ">", code) |> String.split("\n", trim: true)
      assert length(lines) == 80_000
      expected = for i <- 1..4, do: "- " <> String.duplicate("#{i}x", 25)
      assert lines |> Enum.dedup() |> Enum.sort() == expected
    end

    test "raises an ArgumentError if the device has terminated", %{tmp_dir: dir} do
      code = ~S"""
      # stopping the process would stop the whole Erlang VM
      Process.unregister(:user)

      try do
        Exyaml.dump("/dev/stdout", "new")
      rescue
        error -> File.write!(hd(System.argv()), inspect(error.__struct__))
      end

      System.halt(0)
      """

      run_redirected(dir, "", ">", code)
      assert File.read!(Path.join(dir, "result")) == "ArgumentError"
    end

    test "is written also if its file is read-only", %{tmp_dir: dir} do
      code = ~S"""
      IO.puts("before")
      Exyaml.dump("/dev/stdout", "new")
      IO.puts("after")
      """

      assert run_redirected(dir, "chmod 400 \"$out\"", ">", code) == "before\nnew\nafter\n"
    end

    # The code gets the path of a file for its result
    defp run_redirected(dir, setup, redirect, code) do
      out = Path.join(dir, "out.yml")
      command = "out=$1; shift; exec #{redirect}\"$out\"; #{setup}\nexec elixir \"$@\""
      code_paths = Enum.flat_map(:code.get_path(), &["-pa", to_string(&1)])
      args = ["-c", command, "sh", out | code_paths] ++ ["-e", code, Path.join(dir, "result")]
      {_, 0} = System.cmd("sh", args, env: [{"LC_ALL", "C.UTF-8"}])
      File.read!(out)
    end
  end

  test "a device is written directly" do
    assert Exyaml.dump("/dev/null", "new") == :ok
    assert File.stat!("/dev/null").type == :device
  end
end
