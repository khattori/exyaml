defmodule ExyamlTest do
  use ExUnit.Case
  import ExUnit.CaptureIO

  @test_file_path "/tmp/test.yml"

  doctest Exyaml

  test "empty list" do
    assert Exyaml.dumps([]) == "[]\n"
  end

  test "empty map" do
    assert Exyaml.dumps(%{}) == "{}\n"
  end

  test "empty set" do
    assert Exyaml.dumps(MapSet.new()) == "!!set {}\n"
  end

  test "uri" do
    uri = "https://kenta_hattori@eightbirds.com/yamlib"
    assert Exyaml.dumps(URI.parse(uri)) == uri <> "\n"
  end

  test "nested list" do
    assert Exyaml.dumps([1, "foo", [true, 999]]) == "- 1
- foo
- - true
  - 999
"
  end

  test "nested map" do
    assert Exyaml.dumps(%{foo: 999, bar: %{"hoge" => "test"}}) == "foo: 999
bar:
  hoge: test
"
  end

  test "file dump" do
    :ok = Exyaml.dump(@test_file_path, "hello")
    {:ok, io} = File.open(@test_file_path)
    assert "hello\n" == IO.read(io, :eof)

    on_exit(fn ->
      File.close(io)
      File.rm!(@test_file_path)
    end)
  end

  test "dump stdout" do
    assert capture_io(fn -> :ok = Exyaml.dump(1) end) == "1\n"
  end

  test "file dump_all" do
    :ok = Exyaml.dump_all(@test_file_path, ["hello", "world"])
    {:ok, io} = File.open(@test_file_path)
    assert "---\nhello\n---\nworld\n" == IO.read(io, :eof)

    on_exit(fn ->
      File.close(io)
      File.rm!(@test_file_path)
    end)
  end

  test "dump_all stdout" do
    assert capture_io(fn -> :ok = Exyaml.dump_all([1, 2]) end) == "---\n1\n---\n2\n"
  end

  @tag :tmp_dir
  test "dump_all writes nothing to a device for an element that fails", %{tmp_dir: tmp_dir} do
    path = Path.join(tmp_dir, "log.yml")
    append = fn data -> File.open!(path, [:append, :utf8], &Exyaml.dump_all(&1, data)) end

    assert append.([%{"e" => 1}]) == :ok

    # the elements before the one that fails are still written
    for unsupported <- [{1, 2}, %{"e" => {1, 2}}, ["a", {1, 2}]] do
      assert catch_error(append.([2, unsupported, 3]))
    end

    assert File.read!(path) == "---\ne: 1\n" <> String.duplicate("---\n2\n", 3)
    assert Enum.to_list(Exyaml.load_all(path)) == [%{"e" => 1}, 2, 2, 2]
  end

  test "load from stdin" do
    assert capture_io("test", fn ->
             result = Exyaml.load()
             IO.puts("result: " <> result)
           end) == "result: test\n"
  end

  test "load from device" do
    {:ok, io} = File.open(@test_file_path, [:write])
    IO.write(io, "1")
    :ok = File.close(io)
    {:ok, io} = File.open(@test_file_path)
    assert 1 == Exyaml.load(io)

    on_exit(fn ->
      :ok = File.close(io)
      File.rm!(@test_file_path)
    end)
  end

  test "file load" do
    {:ok, io} = File.open(@test_file_path, [:write])
    IO.write(io, "1")
    :ok = File.close(io)
    assert 1 == Exyaml.load(@test_file_path)

    on_exit(fn ->
      File.rm!(@test_file_path)
    end)
  end

  @tag :tmp_dir
  test "load_all and loads_all return a list after reading the whole input", %{tmp_dir: dir} do
    path = Path.join(dir, "all.yml")

    for {yaml, documents} <- [{"", []}, {"a", ["a"]}, {"---\na\n---\nb\n", ["a", "b"]}] do
      File.write!(path, yaml)
      {:ok, device} = StringIO.open(yaml)

      assert Exyaml.loads_all(yaml) === documents
      assert Exyaml.load_all(path) === documents
      assert Exyaml.load_all(device) === documents
      assert IO.read(device, :eof) == :eof
    end
  end

  @tag :tmp_dir
  test "files opened with :utf8 can be given as a device", %{tmp_dir: dir} do
    path = Path.join(dir, "device.yml")
    data = ["é", "テスト", "😀"]

    assert File.open!(path, [:write, :utf8], &Exyaml.dump(&1, data)) == :ok
    assert File.read!(path) == Exyaml.dumps(data)
    assert File.open!(path, [:read, :utf8], &Exyaml.load/1) == data

    assert File.open!(path, [:write, :utf8], &Exyaml.dump_all(&1, data)) == :ok
    assert File.read!(path) == Exyaml.dumps_all(data)
    assert File.open!(path, [:read, :utf8], &Exyaml.load_all/1) == data
  end

  test "load_all from stdin" do
    assert capture_io("test", fn ->
             [result] = Exyaml.load_all() |> Enum.to_list()
             IO.puts("result: " <> result)
           end) == "result: test\n"
  end

  test "load_all from device" do
    {:ok, io} = File.open(@test_file_path, [:write])
    IO.write(io, "Hello\n\world!\n")
    :ok = File.close(io)
    {:ok, io} = File.open(@test_file_path)
    assert ["Hello world!"] == Exyaml.load_all(io)

    on_exit(fn ->
      :ok = File.close(io)
      File.rm!(@test_file_path)
    end)
  end

  test "file load_all" do
    {:ok, io} = File.open(@test_file_path, [:write])
    IO.write(io, "Hello\nworld!\n")
    :ok = File.close(io)
    assert ["Hello world!"] == Exyaml.load_all(@test_file_path)

    on_exit(fn ->
      File.rm!(@test_file_path)
    end)
  end

  @tag :tmp_dir
  test "files and string devices are closed on failure", %{tmp_dir: tmp_dir} do
    path = Path.join(tmp_dir, "test.yml")
    File.write!(path, "a: [\n")

    # files monitor and string devices link to the process that opened them
    device_pids = fn ->
      info = Process.info(self(), [:monitored_by, :links])
      info[:monitored_by] ++ info[:links]
    end

    for {name, fun} <- [
          load: fn -> Exyaml.load(path) end,
          load_all: fn -> Exyaml.load_all(path) end,
          loads: fn -> Exyaml.loads("a: [\n") end,
          loads_all: fn -> Exyaml.loads_all("a: [\n") end,
          dumps: fn -> Exyaml.dumps({1, 2}) end,
          dumps_all: fn -> Exyaml.dumps_all([1, {1, 2}]) end
        ] do
      before = device_pids.()
      assert catch_error(fun.())

      # a closed device may still be exiting, so wait for it to finish
      for pid <- device_pids.() -- before do
        ref = Process.monitor(pid)
        assert_receive {:DOWN, ^ref, _, _, _}, 1000, "#{name} left #{inspect(pid)} open"
      end
    end
  end

  describe "single-line strings that need quotes" do
    for {reason, strings} <- [
          null: ~w(null Null NULL ~),
          bool: ~w(true True TRUE false False FALSE),
          integer: ~w(0 123 -1 +1 017 0x1F 0o17 + 0x),
          float: ~w(1.5 -1.5 1. .5 1e3 1.5E-3 .inf +.INF -.Inf .nan .NaN),
          timestamp: ["2020-01-01", "12:34:56", "2020-01-01 00:00:00", "2020-01-01T00:00:00Z"],
          # yamerl also resolves strings that merely contain a date or end with a time
          text_with_timestamp: ["due 2020-01-01 at noon", "due at 12:34:56", "2020-99-99"],
          mapping: ["a: b", "a:", ":", ": a", "a:\tb", "? a", "?", ":[", ":{x", ":,"],
          sequence: ["- x", "-", "-\tx"],
          comment: ["foo #bar", "foo\t#bar", "#foo"],
          outer_space: [" lead", "trail ", "\tlead", "trail\t", " "],
          indicator: ["[x", "]", "{x", "}", ",x", "*a", "&a", "!a", "|", ">", "%a", "@a", "`a"],
          quote: ["\"q", "'q", "'", "''", "it's: x"],
          document_marker: ["---", "--- a", "...", "... a"],
          byte_order_mark: ["\uFEFF", "\uFEFFa", "a\uFEFFb"],
          carriage_return: ["a\rb", "\r", "a\r\"\\b"]
        ] do
      test "round-trip in every position: #{reason}" do
        for string <- unquote(strings) do
          for data <- [
                string,
                [string],
                %{"k" => string},
                %{string => 1},
                [%{"k" => [string, %{string => string}]}]
              ] do
            yaml = Exyaml.dumps(data)
            assert {yaml, Exyaml.loads(yaml)} == {yaml, data}
          end
        end
      end
    end

    test "are single-quoted, with inner single quotes doubled" do
      assert Exyaml.dumps("true") == "'true'\n"
      assert Exyaml.dumps("it's: x") == "'it''s: x'\n"
      assert Exyaml.dumps(%{"123" => "a: b"}) == "'123': 'a: b'\n"
    end

    test "are double-quoted when they contain a carriage return" do
      assert Exyaml.dumps("a\r\"\\b") == ~S("a\r\"\\b") <> "\n"
    end
  end

  describe "multi-line strings" do
    for {reason, strings} <- [
          plain: ["a\nb", "a\nb\n", "\na", "a\n\nb", "a\n  b", "a\n ", "---\na\n...\nb"],
          trailing_newlines: ["a\n\n", "a\nb\n\n\n", "\n", "\n\n", " \n"],
          leading_space: ["  a\nb", "\n  a\nb", " \na", "\n \n"],
          carriage_return: ["a\r\nb", "a\r\nb\r\n", "a\rb\nc", "\r\n"],
          byte_order_mark: ["\uFEFFa\nb", "a\n\uFEFFb"]
        ] do
      test "round-trip in every position: #{reason}" do
        for string <- unquote(strings) do
          for data <- [
                string,
                [string, 1],
                %{"k" => string},
                %{string => 1},
                [%{"k" => [string, %{string => string}]}]
              ] do
            yaml = Exyaml.dumps(data)
            assert {yaml, Exyaml.loads(yaml)} == {yaml, data}
          end
        end
      end
    end

    test "are double-quoted when a literal block cannot represent them" do
      assert Exyaml.dumps("a\n\n") == ~S("a\n\n") <> "\n"
      assert Exyaml.dumps("  a\nb") == ~S("  a\nb") <> "\n"
      # libyaml rejects a literal block that starts with a tab
      assert Exyaml.dumps("\ta\nb") == ~S("\ta\nb") <> "\n"
      assert Exyaml.dumps("a\r\nb") == ~S("a\r\nb") <> "\n"
    end

    test "end with a single newline in the output" do
      assert Exyaml.dumps("a\n") == "|\n  a\n"
      assert Exyaml.dumps("a\nb\n") == "|\n  a\n  b\n"
    end
  end

  describe "atoms and URIs" do
    @strings ["", "a: b", "a #b", "#a", "123", "null", "True", "- a", "a\nb", "a\n\n", "\v"] ++
               ["foo", "日本語", "it's", "Elixir.Foo.Bar", "2020-01-01", "[a, b]"]

    test "load back as strings in every position" do
      for string <- @strings, value <- [String.to_atom(string), %URI{path: string}] do
        for {data, loaded} <- [
              {value, string},
              {[value, 1], [string, 1]},
              {%{"k" => value}, %{"k" => string}},
              {%{value => 1}, %{string => 1}},
              {%{[value] => %{value => value}}, %{[string] => %{string => string}}}
            ] do
          yaml = Exyaml.dumps(data)
          assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
        end
      end
    end

    test "are dumped like the same string" do
      for string <- @strings do
        assert Exyaml.dumps(String.to_atom(string)) == Exyaml.dumps(string)
        assert Exyaml.dumps(%URI{path: string}) == Exyaml.dumps(string)
      end

      assert Exyaml.dumps("a b": 1, "c: d": 2) == "!!omap\n- a b: 1\n- 'c: d': 2\n"
    end

    test "nil and booleans are not quoted" do
      assert Exyaml.dumps([true, false, nil]) == "- true\n- false\n- \n"
      assert Exyaml.dumps(%{[true, nil] => false}) == "[true, null]: false\n"
    end
  end

  describe "infinity and NaN" do
    @special_floats [{:"+inf", ".inf"}, {:"-inf", "-.inf"}, {:nan, ".nan"}]

    test "are dumped as numbers" do
      for {atom, text} <- @special_floats do
        assert Exyaml.dumps(atom) == text <> "\n"
        assert Exyaml.dumps([atom]) == "- #{text}\n"
        assert Exyaml.dumps(%{atom => atom}) == "#{text}: #{text}\n"
        # keys and set items on one line
        assert Exyaml.dumps(%{[atom] => 1}) == "[#{text}]: 1\n"
        assert Exyaml.dumps(%{%{atom => atom} => 1}) == "{#{text}: #{text}}: 1\n"
      end
    end

    test "round-trip in every position" do
      for {atom, _text} <- @special_floats,
          data <- [
            atom,
            [atom, [atom]],
            %{atom => atom},
            %{"a" => %{atom => [atom]}},
            [{atom, atom}],
            MapSet.new([atom, [atom]]),
            %{[atom] => 1},
            %{%{atom => atom} => 1},
            %{[{atom, atom}] => 1},
            %{MapSet.new([atom]) => 1}
          ] do
        assert data |> Exyaml.dumps() |> Exyaml.loads() == data
      end
    end

    test "differ from strings with the same text" do
      for {atom, text} <- @special_floats,
          string <- [Atom.to_string(atom), text],
          data <- [[atom, string], %{atom => 1, string => 2}, %{[atom, string] => 1}] do
        assert data |> Exyaml.dumps() |> Exyaml.loads() == data
      end
    end
  end

  describe "structs that are not supported" do
    test "raise an error in every position" do
      for value <- [
            1..0//1,
            1..3,
            Date.range(~D[2020-01-02], ~D[2020-01-01], 1),
            Stream.map([], & &1),
            Stream.map([1], & &1),
            # looks like the entries of a map
            Stream.map([a: 1], & &1),
            # never ends
            Stream.map(Stream.cycle([{1, 1}]), & &1),
            ~r/a/
          ],
          data <- [
            value,
            [value],
            [a: value],
            %{"k" => value},
            %{value => 1},
            %{[value] => 1},
            %{%{1 => value} => 1},
            MapSet.new([value])
          ] do
        assert_raise ArgumentError, ~r/^cannot dump a struct of type /, fn ->
          Exyaml.dumps(data)
        end
      end
    end

    test "are named in the error" do
      assert_raise ArgumentError, "cannot dump a struct of type Range", fn ->
        Exyaml.dumps(%{"a" => [1..0//1]})
      end
    end
  end

  describe "map keys" do
    @long String.duplicate("x", 1100)

    for {reason, keys} <- [
          null: [nil, [nil], %{nil => nil}],
          list: [[1], [1, 2], [[], %{}], ["a, b", "]", "it's", "true", nil, 1.5]],
          map: [%{"a" => 1, "b" => 2}, %{"a" => [1, %{"b" => "c: d"}]}],
          multi_line: ["a\nb", "a\r\nb\n\n", ["a\nb"], %{"a\nb" => "c\nd"}],
          binary: [<<0, 1, 2>>, :binary.copy(<<0, 1, 2, 3>>, 40), [<<0, 1, 2>>]],
          date: [~D[2020-01-01], [~D[2020-01-01], ~T[12:34:56], ~N[2020-01-01 00:00:00]]],
          key_in_key: [
            %{[1] => 2},
            %{%{"a" => 1} => 2},
            [%{[1] => 2}],
            %{%{%{[1] => 2} => 3} => 4}
          ],
          long: [@long, @long <> "\nb", [@long], %{@long => 1}, %{[@long] => %{@long => 1}}]
        ] do
      @keys keys
      test "round-trip in every position: #{reason}" do
        for key <- @keys do
          for data <- [%{key => 1}, %{key => [1, 2]}, [%{"k" => [%{key => %{key => "a\nb"}}]}, 1]] do
            yaml = Exyaml.dumps(data)
            assert {yaml, Exyaml.loads(yaml)} == {yaml, data}
          end
        end
      end
    end

    test "nil is written as null only when it is a key" do
      assert Exyaml.dumps(%{nil => 1}) == "null: 1\n"
      assert Exyaml.dumps(%{nil => nil}) == "null: \n"
      assert Exyaml.dumps(%{"a" => nil}) == "a: \n"
      assert Exyaml.dumps([nil, 1]) == "- \n- 1\n"

      for data <- [%{nil => nil}, %{nil => 1, "null" => 2}, [%{nil => [nil]}]] do
        assert Exyaml.loads(Exyaml.dumps(data)) == data
      end
    end

    test "are written on one line" do
      assert Exyaml.dumps(%{"a\nb" => 1}) == ~S("a\nb": 1) <> "\n"
      assert Exyaml.dumps(%{[1, "a"] => "x"}) == ~S([1, "a"]: x) <> "\n"
      assert Exyaml.dumps(%{%{[1] => nil} => "x"}) == "{[1]: null}: x\n"
    end

    # YAML limits keys without "? " to 1024 characters
    test "longer than 1024 characters are explicit" do
      key = String.duplicate("x", 1024)
      assert Exyaml.dumps(%{key => 1}) == key <> ": 1\n"
      assert Exyaml.dumps(%{(key <> "x") => 1}) == "? " <> key <> "x\n: 1\n"
      assert Exyaml.dumps(%{%{@long => 1} => 2}) == ~s(? {? "#{@long}" : 1}\n: 2\n)
    end
  end

  test "strings that are safe as they are stay unquoted" do
    for string <- [
          "hello",
          "foo bar",
          "it's",
          "日本語",
          "voilà",
          "a:b",
          "a#b",
          "-foo",
          "--foo",
          "?foo",
          "https://example.com/a?b=c#d",
          "192.168.0.1",
          "1.2.3",
          "3 cats",
          "1_000",
          "nullable",
          "yes"
        ] do
      assert Exyaml.dumps(string) == string <> "\n"
      assert Exyaml.loads(Exyaml.dumps(string)) == string
    end
  end

  test "syntax errors with several messages from yamerl raise a ParseError" do
    unmatched = "The sequence closing character doesn't match any opening character"

    for {yaml, message} <- [
          # an error and a warning
          {"c: {1\nd: ]\n",
           "A sequence closing character is used to close a mapping collection: line 2, col 4"},
          # the first of several errors
          {"]\n[", unmatched <> ": line 1, col 1"},
          {"a: 1\nb: ]\nc: ]\n", unmatched <> ": line 2, col 4"}
        ],
        load <- [&Exyaml.loads/1, &Exyaml.loads_all/1] do
      assert_raise Exyaml.ParseError, message, fn -> load.(yaml) end
    end
  end

  describe "the line of an error" do
    @describetag :tmp_dir

    for {reason, cases} <- [
          "after other documents": [
            {"---\na: 1\n---\nb: 1\n- x\n", "line 5, col 1"},
            {"---\na: 1\n---\nb: 1\n---\nc: \f\n", "line 6, col 4"},
            {"---\na: 1\n---\n\n---\n]", "line 6, col 1"},
            # the separator line itself
            {"a: 1\n--- ]\n", "line 2, col 5"}
          ],
          "after the end of a document": [
            {"a: 1\n...\nb: 1\n- x\n", "line 4, col 1"},
            {"a: 1\n...\n\n# c\n---\nb: ]\n", "line 6, col 4"},
            {"a: 1\n...\n...\nb: ]\n", "line 4, col 4"}
          ],
          "after comments and directives": [
            {"# c\n---\na: ]\n", "line 3, col 4"},
            {"%YAML 1.2\n---\na: ]\n", "line 3, col 4"},
            {"\n\n# c\n--- \na: ]\n", "line 5, col 4"}
          ],
          "with other line breaks": [
            {"a: 1\r\n---\r\nb: ]\r\n", "line 3, col 4"}
          ],
          "for all kinds of errors": [
            {"a\n---\nb: !!int x\n", "line 3, col 10"},
            {"a\n---\n!!set {b: 1}\n", "line 3, col 11"},
            {"a\n---\n!!omap\n- {}\n", "line 4, col 3"},
            {"a\n---\nb: *x\n", "line 3, col 4"},
            {"a\n---\nb: &x {c: 1} ]\n", "line 3, col 14"},
            {"a\n---\nb: [1", "line 3, col 6"},
            {"a\n---\n- [\n  {a: b:", "line 4, col 9"},
            {"a\n---\nk:\n  !!set\n  ? a\nb: ]\n", "line 6, col 4"}
          ]
        ] do
      @cases cases
      test "is counted from the start of the input: #{reason}", %{tmp_dir: tmp_dir} do
        path = Path.join(tmp_dir, "error.yml")

        for {yaml, position} <- @cases do
          File.write!(path, yaml)

          for load <- [
                fn -> yaml |> Exyaml.loads_all() |> Enum.to_list() end,
                fn -> path |> Exyaml.load_all() |> Enum.to_list() end
              ] do
            error = assert_raise Exyaml.ParseError, load
            message = Exception.message(error)
            assert {yaml, message} == {yaml, "#{error.message}: #{position}"}
          end
        end
      end
    end
  end

  @tag :tmp_dir
  test "input that ends with a colon in a flow collection raises a ParseError", %{tmp_dir: dir} do
    path = Path.join(dir, "test.yml")

    for {yaml, position} <- [
          {"{:", "line 1, col 3"},
          {"[:", "line 1, col 3"},
          {"{a:", "line 1, col 4"},
          {"[a :", "line 1, col 5"},
          {"x: {a: 1, b:", "line 1, col 13"},
          {"---\n- [\n  {a: b:", "line 3, col 9"},
          # the position must not be after the last line
          {"[|\n:", "line 2, col 3"}
        ],
        load <- [&Exyaml.loads/1, &Exyaml.loads_all/1, &load_file(path, &1)] do
      # the parser must not run forever
      task = Task.async(fn -> catch_error(load.(yaml)) end)
      result = Task.yield(task, 2000) || Task.shutdown(task, :brutal_kill)

      assert {:ok, %Exyaml.ParseError{} = error} = result, "no result for #{inspect(yaml)}"
      assert Exception.message(error) == "Unfinished flow collection: " <> position
    end
  end

  test "an escape that is cut off after a colon raises a ParseError" do
    for {yaml, position} <- [
          {~S("\u12:), "line 1, col 1"},
          {~S("\U0001:), "line 1, col 1"},
          {~S({"\u12:), "line 1, col 2"}
        ] do
      message = "Unexpected end-of-stream while parsing flow scalar: " <> position
      assert_raise Exyaml.ParseError, message, fn -> Exyaml.loads(yaml) end
    end
  end

  test "text that ends with a colon is loaded without an additional character" do
    for {yaml, value} <- [
          {"a:", %{"a" => nil}},
          {"a: |\n  x:", %{"a" => "x:"}},
          # yamerl has not processed the colon yet when the input ends
          {"|\n:", ":"},
          {">\n:", ":"},
          {"a: >-\n  {:", %{"a" => "{:"}},
          {"a: '{:'", %{"a" => "{:"}},
          {"{a: 1}", %{"a" => 1}},
          {"{:}", %{nil => nil}}
        ] do
      assert Exyaml.loads(yaml) == value
    end
  end

  defp load_file(path, yaml) do
    File.write!(path, yaml)
    Exyaml.load(path)
  end

  describe "UTF-8 files" do
    @describetag :tmp_dir

    # é is in Latin-1, 日本語 needs three bytes per character, and 😀 needs four
    @utf8_data %{"日本語" => ["é", "日本語", "😀", "1行目\n2行目"], "ascii" => 1}

    setup %{tmp_dir: tmp_dir}, do: {:ok, path: Path.join(tmp_dir, "test.yml")}

    test "dump writes UTF-8 bytes", %{path: path} do
      for string <- ["é", "日本語", "😀"] do
        assert Exyaml.dump(path, string) == :ok
        assert File.read!(path) == string <> "\n"
      end
    end

    test "dump_all writes UTF-8 bytes", %{path: path} do
      assert Exyaml.dump_all(path, ["é", "日本語"]) == :ok
      assert File.read!(path) == "---\né\n---\n日本語\n"
    end

    test "load reads UTF-8 bytes", %{path: path} do
      File.write!(path, "日本語: é\n")
      assert Exyaml.load(path) == %{"日本語" => "é"}
    end

    test "load_all reads UTF-8 bytes", %{path: path} do
      File.write!(path, "---\né\n---\n日本語\n")
      assert Enum.to_list(Exyaml.load_all(path)) == ["é", "日本語"]
    end

    test "load skips a byte order mark", %{path: path} do
      File.write!(path, "\uFEFFkey: 日本語\n")
      assert Exyaml.load(path) == %{"key" => "日本語"}
    end

    test "load and load_all name the file that cannot be opened", %{path: path, tmp_dir: dir} do
      for load <- [&Exyaml.load/1, &Exyaml.load_all/1],
          {path, reason} <- [{path, :enoent}, {dir, :eisdir}] do
        error = assert_raise File.Error, fn -> load.(path) end
        assert %File.Error{path: ^path, reason: ^reason} = error
        assert Exception.message(error) =~ path
      end
    end

    test "load raises a ParseError with the line that is not UTF-8", %{path: path} do
      utf16 = <<0xFF, 0xFE>> <> :unicode.characters_to_binary("a: 1\n", :utf8, {:utf16, :little})

      for {bytes, line} <- [
            {<<"caf", 0xE9, "\n">>, 1},
            {<<"a: 1\nb: 2\nc: ", 0xFF, "\n">>, 3},
            # the last character is cut off
            {<<"a: 1\nb: ", 0xE6, 0x97>>, 2},
            {utf16, 1}
          ] do
        File.write!(path, bytes)
        message = "Invalid UTF-8 encoding: line #{line}"
        assert_raise Exyaml.ParseError, message, fn -> Exyaml.load(path) end
      end
    end

    test "load_all counts lines from the start of the file", %{path: path} do
      File.write!(path, <<"---\na: 1\n---\nb: ", 0xE9, "\n">>)

      assert_raise Exyaml.ParseError, "Invalid UTF-8 encoding: line 4", fn ->
        Exyaml.load_all(path)
      end
    end

    test "round-trip", %{path: path} do
      :ok = Exyaml.dump(path, @utf8_data)
      assert Exyaml.load(path) == @utf8_data

      :ok = Exyaml.dump_all(path, [@utf8_data, "日本語"])
      assert Enum.to_list(Exyaml.load_all(path)) == [@utf8_data, "日本語"]
    end
  end
end
