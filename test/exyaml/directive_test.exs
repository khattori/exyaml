defmodule Exyaml.DirectiveTest do
  # ディレクティブの後に「---」がない入力（#48）と、ディレクティブの効果（#86）
  use ExUnit.Case, async: true

  @directives ["%YAML 1.1", "%YAML 1.2", "%TAG ! tag:x,2000:", "%FOO bar", "%日本"]

  test "content after a directive without --- is an error" do
    for {content, line, col} <- [
          {"1", 2, 1},
          {"1.5", 2, 1},
          {"true", 2, 1},
          {"yes", 2, 1},
          {"abc", 2, 1},
          {"a: 1", 2, 1},
          {"a: 1\n---\nb", 2, 1},
          {"# c\n\n  a: 1", 4, 3},
          {"- a", 2, 1},
          {"? a", 2, 1},
          {"[a]", 2, 1},
          {"{a: 1}", 2, 1},
          {"'a'", 2, 1},
          {"|\n a", 2, 1},
          {"&x a", 2, 1},
          {"!!str a", 2, 1},
          {"!!str &x a", 2, 1},
          {"---a", 2, 1},
          {"...# c", 2, 1},
          {"%FOO\na", 3, 1}
        ],
        directive <- @directives,
        {before, lines} <- [{"", 0}, {"\uFEFF", 0}, {"a: 1\n...\n", 2}, {"# c\n", 1}],
        rest <- ["", "\n"],
        break <- ["\n", "\r\n"] do
      yaml = String.replace(before <> directive <> "\n" <> content <> rest, "\n", break)
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads_all(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Missing \"---\" after a directive: line #{line + lines}, col #{col}"}
    end
  end

  test "directives before --- are accepted" do
    for directive <- @directives,
        {content, docs} <- [
          {"---\na: 1", [%{"a" => 1}]},
          {"--- a", ["a"]},
          {"--- 1\n--- 2", [1, 2]},
          {"---\n%FOO\n", ["%FOO"]},
          {"# c\n\n---\na", ["a"]},
          {"%FOO\n---\na", ["a"]},
          {"---", [nil]},
          {"---\t", [nil]},
          # 内容がなければ、文書はない
          {"", []},
          {"# c", []},
          {"...\na: 1", [%{"a" => 1}]},
          {"... # c\na: 1", [%{"a" => 1}]},
          {"...\t#\na: 1", [%{"a" => 1}]}
        ],
        {before, first} <- [{"", []}, {"a: 1\n...\n", [%{"a" => 1}]}],
        rest <- ["", "\n"] do
      yaml = before <> directive <> "\n" <> content <> rest
      assert {yaml, Exyaml.loads_all(yaml)} == {yaml, first ++ docs}
    end
  end

  test "... with a comment ends the document like ... alone" do
    for mark <- ["...", "... # c", "...\t#"] do
      assert Exyaml.loads_all("a\n#{mark}\nb") == ["a", "b"]
      assert Exyaml.loads_all("a: |\n  x\n#{mark}\nb") == [%{"a" => "x\n"}, "b"]
      assert Exyaml.loads_all("a\n#{mark}") == ["a"]
      assert Exyaml.loads_all("a\n#{mark}\n\uFEFF%YAML 1.1\n---\nb") == ["a", "b"]
      assert Exyaml.loads_all("a: \"x\"\n#{mark}\nb") == [%{"a" => "x"}, "b"]
    end

    # 「#」の前に空白がなければ、コメントではない
    assert Exyaml.loads("a\n...# c\nb") == "a ...# c b"
  end

  test "... with a comment is text inside a quoted string" do
    for q <- ["\"", "'"],
        {text, value} <- [
          {"x\n... # b", "x ... # b"},
          {"x\n... # b\n y", "x ... # b y"},
          {"\n... # b", " ... # b"},
          {"x\n\n...\t# b\n... # c", "x\n...\t# b ... # c"}
        ] do
      quoted = q <> text <> q
      assert Exyaml.loads_all("k: #{quoted}\nl: 1\n") == [%{"k" => value, "l" => 1}]
      assert Exyaml.loads_all("- #{quoted}\n- c\n") == [[value, "c"]]
      assert Exyaml.loads_all("[#{quoted}, c]") == [[value, "c"]]
      assert Exyaml.loads_all("--- #{quoted}\n... # c\nd") == [value, "d"]
    end
  end

  test "text that starts with % is not a directive inside a document" do
    assert Exyaml.loads("a\n%FOO") == "a %FOO"
    assert Exyaml.loads("a: b\n %YAML 1.1") == %{"a" => "b %YAML 1.1"}
    assert Exyaml.loads("a: |\n  %YAML 1.1\n  1") == %{"a" => "%YAML 1.1\n1"}
  end

  test "%TAG declares a tag handle for the next document" do
    for {tag, content, value} <- [
          {"!e!str", "1", "1"},
          {"!e!int", "'1'", 1},
          {"!e!set", "{a, b}", MapSet.new(["a", "b"])},
          {"!e!binary", "YQ==", "a"},
          {"!e!str", "&x 1", "1"}
        ],
        yaml_content <- ["#{tag} #{content}", "&y #{tag} #{content}"],
        {handle, prefix, suffix_from} <- [
          {"!e!", "tag:yaml.org,2002:", "!e!"},
          {"!", "tag:yaml.org,2002:", "!"},
          {"!!", "tag:yaml.org,2002:", "!!"},
          {"!a-1!", "tag:yaml.org,2002:", "!a-1!"}
        ],
        not (yaml_content =~ "&y" and content =~ "&x"),
        {before, after_} <- [{"", "\n"}, {"%YAML 1.1\n", "\n# c\n\n"}, {"%FOO\n", " # c\n"}],
        break <- ["\n", "\r\n"] do
      node = String.replace(yaml_content, "!e!", suffix_from)

      for {start, term} <- [
            {"--- #{node}", value},
            {"---\na: #{node}\n", %{"a" => value}},
            {"---\n- #{node}\n- 1\n", [value, 1]}
          ] do
        yaml =
          String.replace(before <> "%TAG #{handle} #{prefix}" <> after_ <> start, "\n", break)

        assert {yaml, Exyaml.loads_all(yaml)} == {yaml, [term]}
      end
    end

    # 途中までの名前と、続けて書いた複数の定義
    yaml = "%TAG !a! tag:yaml.org,2002:s\n%TAG !b! tag:yaml.org,2002:\n---\n[!a!tr 1, !b!str 2]"
    assert Exyaml.loads(yaml) == ["1", "2"]

    # 同じ名前の定義が複数あれば、最後のもの
    yaml = "%TAG !a! tag:x,2000:\n%TAG !a! tag:yaml.org,2002:\n---\n!a!str 1"
    assert Exyaml.loads(yaml) == "1"
  end

  test "a tag handle declared with %TAG replaces the default one" do
    for {handle, tag} <- [{"!!", "!!str"}, {"!e!", "!e!str"}, {"!", "!str"}] do
      yaml = "%TAG #{handle} tag:example.com,2000:\n---\na: #{tag} 1"

      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert Exception.message(error) ==
               ~s(Tag "tag:example.com,2000:str" unrecognized by any module: line 3, col 4)
    end

    # タグのない値と、「!」だけのタグには影響しない
    for handle <- ["!", "!!"] do
      yaml = "%TAG #{handle} tag:example.com,2000:\n---\n[1, true, a, ! 1, {b: null}]"
      assert Exyaml.loads(yaml) == [1, true, "a", "1", %{"b" => nil}]
    end
  end

  test "a tag handle declared with %TAG is only valid in one document" do
    directive = "%TAG !e! tag:yaml.org,2002:\n"

    for next <- ["---\n", "...\n", "...\n---\n", "...\n%FOO\n---\n"] do
      yaml = directive <> "--- !e!str 1\n" <> next
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads_all(yaml <> "!e!str 1") end
      assert Exception.message(error) =~ ~s(Tag handle "!e!" never declared: line )

      assert ["1" | _] = Exyaml.loads_all(yaml <> "!!str 1")
    end

    # 「---」の前に「...」があれば、文書はなく、定義も終わる
    error =
      assert_raise Exyaml.ParseError, fn -> Exyaml.loads(directive <> "...\n!e!str 1") end

    assert Exception.message(error) == ~s(Tag handle "!e!" never declared: line 3, col 1)
    assert Exyaml.loads("%YAML 2.0\n...\na") == "a"

    yaml = directive <> "--- !e!str 1\n...\n" <> directive <> "--- !e!str 2"
    assert Exyaml.loads_all(yaml) == ["1", "2"]
  end

  test "a long prefix in %TAG is shortened in error messages" do
    prefix = "tag:example.com,2000:" <> String.duplicate("a", 100_000)
    assert Exyaml.loads("%TAG !e! #{prefix}\n---\n!!str 1") == "1"

    # 切り詰めたことが分かるようにする
    for {length, shown} <- [
          {100, String.slice(prefix, 0, 100)},
          {101, String.slice(prefix, 0, 100) <> "..."},
          {100_000, String.slice(prefix, 0, 100) <> "..."}
        ] do
      yaml = "%TAG !e! #{String.slice(prefix, 0, length)}\n---\n!e!str 1"
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert Exception.message(error) ==
               ~s(Tag "#{shown}str" unrecognized by any module: line 3, col 1)
    end
  end

  test "%YAML with an unsupported major version is an error" do
    for version <- ["2.0", "3.1", "0.9", String.duplicate("2", 1000) <> ".0"],
        {before, line} <- [{"", 1}, {"a\n...\n", 3}, {"# c\n%FOO\n", 3}, {"%YAML 1.2\n", 2}],
        after_ <- ["", "# c\n%TAG ! tag:x,2000:\n\n"],
        content <- ["", " a", "\na: 1\n"] do
      yaml = before <> "%YAML #{version}\n" <> after_ <> "---" <> content
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads_all(yaml) end

      # 「---」ではなく、ディレクティブの位置
      assert {yaml, Exception.message(error)} ==
               {yaml, "Unsupported YAML version: line #{line}, col 1"}
    end

    # 数字が長すぎる場合は、「---」がなくてもエラーにする
    long = String.duplicate("1", 1000)

    for version <- [
          "1." <> String.duplicate("1", 101),
          "1.0" <> long,
          "1.0" <> String.duplicate("1", 101),
          "1." <> String.duplicate("0", 101) <> String.duplicate("1", 101),
          "1." <> long,
          long <> ".1",
          "1.1" <> long <> " # c",
          long
        ],
        rest <- ["", "\n", "\n---\na"] do
      error =
        assert_raise Exyaml.ParseError, fn -> Exyaml.loads_all("# c\n%YAML #{version}#{rest}") end

      assert Exception.message(error) == "Unsupported YAML version: line 2, col 1"
    end

    for minor <- [String.duplicate("9", 100), "0" <> String.duplicate("9", 100)] do
      assert Exyaml.loads("%YAML 1.#{minor}\n---\na") == "a"
    end

    assert Exyaml.loads("a: |\n  %YAML 1.#{long}\n") == %{"a" => "%YAML 1.#{long}\n"}
    assert Exyaml.loads("# %YAML 1.#{long}\n%FOO #{long}\n---\na") == "a"

    # 複数あれば、最後のもの
    assert Exyaml.loads("%YAML 2.0\n%YAML 1.2\n---\na") == "a"

    for version <- ["1.0", "1.1", "1.2", "1.3"] do
      yaml = "%YAML #{version}\n---\n[1, 1.5, yes, true, 0o17, 017, ~]"
      assert Exyaml.loads(yaml) == [1, 1.5, "yes", true, 15, 17, nil]
    end
  end

  describe "a directive without \"...\" before it" do
    test "is an error" do
      for {yaml, line} <- [
            {"a: 'x'\n%TAG !! tag:x,2000:\n---\n!!str b", 2},
            {"a: 'x'\r\n%TAG !e! tag:e,2000:\r\n---\r\nb", 2},
            {"---\n# c\n\n%YAML\t1.2\n---\nb", 4},
            {"a: &x\n  b: &y 'z'\n%TAG !e! tag:e,2000:\n---\nb", 3},
            {"---\n%TAG !e! tag:e,2000:\n---\n", 2},
            {"a\n---\n'b'\n...\nc: []\n%TAG !! x: 1", 6},
            {"k: |\n  x\n%YAML 1.2: 1\n", 3},
            # 文字列として渡される前に、yamerlがエラーにするもの
            {"a: 1\n%YAML 1.2\n---\nb", 2},
            {"a: 1\r\n%YAML 1.2\r\n---\r\nb", 2},
            {"- &x a\n\n%TAG !e! tag:e\n# c\n\n--- b", 3},
            {"'a'\n%YAML 1.2\n---\nb", 2},
            {"a\n...\nb: [1]\n%YAML 1.2", 4},
            {"a: |\n  x\n%YAML 1.2\nb: 1", 3},
            {"--- |\n  x\n%YAML 1.2\n---\nb", 3},
            # リストの後
            {"- a\n%TAG !e! tag:e,2000:\n---\nb", 2},
            {"- a: [1]\n- &x\n%TAG !e! tag:e,2000:\n---\nb", 3},
            # ディレクティブが続く場合
            {"a: 1\n%YAML 1.2\n%TAG !e! tag:e,2000:\n---\nb", 2},
            {"- a\n%TAG !e! tag:e\n\n%YAML 1.2\n%TAG ! x:\n--- b", 2},
            {"{a: 1}\n%YAML 1.2\n%TAG !e! tag:e,2000:\n---\nb", 2}
          ] do
        error = catch_error(Exyaml.loads_all(yaml))

        assert {yaml, error} ==
                 {yaml,
                  %Exyaml.ParseError{
                    message: "Missing \"...\" before a directive",
                    line: line,
                    col: 1
                  }}
      end
    end

    test "does not hide earlier errors" do
      for {yaml, position} <- [
            {"--- }\r\n%TAG !! x: 1 a", "line 1, col 5"},
            {"---\n}\n\n%TAG !! x: 1}", "line 2, col 1"}
          ] do
        error = catch_error(Exyaml.loads_all(yaml))
        assert Exception.message(error) =~ ~r/closing character.*: #{position}$/
      end
    end

    test "is not found in flow collections" do
      assert Exyaml.loads("[a,\n%TAG x]") == ["a", "%TAG x"]
      assert Exyaml.loads("k: {a: 1,\n%YAML 1: 1}") == %{"k" => %{"a" => 1, "%YAML 1" => 1}}

      for {yaml, message} <- [
            {"a: [1,\n%TAG !e! tag:e,2000:\n---\nb", ~r/^Unfinished flow collection: line 2,/},
            {"['a'\n%YAML 1.2]",
             ~r/^Unexpected value after another value, a "," may be missing: line 2, col 1$/}
          ] do
        error = catch_error(Exyaml.loads_all(yaml))
        assert Exception.message(error) =~ message
      end
    end

    test "does not change other errors" do
      for {yaml, message} <- [
            {"a: 1\n%YAML: 1.2\n%x y\n", ~r/^Expected .*: line 3, col 1$/},
            {"- a\n%TAG: 1\n", ~r/^Invalid sequence: line 2, col 1$/},
            {"--- |\n  x\n%y\n%YAML 1.2\n", ~r/^Invalid block scalar .*: line 3, col 1$/},
            {"a: 1\nb\n%YAML 1.2\n---", ~r/^Expected .*: line 2, col 1$/},
            {"'x\n%TAG y' z", ~r/^Unexpected value after another value: line 2, col 9$/},
            {"%YAML 2000x\n---\na", ~r/YAML directive: line 1, /}
          ] do
        error = catch_error(Exyaml.loads_all(yaml))
        assert Exception.message(error) =~ message
      end
    end

    test "is text inside other text" do
      assert Exyaml.loads("--- |\n%TAG x\n") == "%TAG x\n"
      assert Exyaml.loads("--- >-\n%YAML 1.2\n%TAG x") == "%YAML 1.2 %TAG x"
      assert Exyaml.loads("--- a\n%YAML 1.2") == "a %YAML 1.2"
      assert Exyaml.loads("a: 'x\n%TAG x'") == %{"a" => "x %TAG x"}
      assert Exyaml.loads("a: \"x\n%TAG x\"") == %{"a" => "x %TAG x"}
      assert Exyaml.loads("[a\n%TAG x]") == ["a %TAG x"]
      assert Exyaml.loads("a: 1 # x\n# %TAG x") == %{"a" => 1}
    end

    test "is not found in other text that starts with %" do
      assert Exyaml.loads("fmt: %d items\n%z: %\n%TAGS a: 1\n%YAML: 2") ==
               %{"fmt" => "%d items", "%z" => "%", "%TAGS a" => 1, "%YAML" => 2}

      assert Exyaml.loads("- %TAG x\n- %YAML 1.2") == ["%TAG x", "%YAML 1.2"]
    end

    test "is not written" do
      for data <- ["%TAG x", %{"%TAG !! x" => 1, "a" => []}, %{"a" => "b", "%YAML 1.2" => nil}] do
        assert data |> Exyaml.dumps() |> Exyaml.loads() == data
      end
    end
  end
end
