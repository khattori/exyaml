defmodule Exyaml.DirectiveTest do
  # ディレクティブの後に「---」がない入力（#48）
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
end
