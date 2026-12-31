defmodule Exyaml.TabTest do
  # タブを含む、空白だけの行（#87）と、記号の後や行の始めのタブ（#80、#92）
  use ExUnit.Case, async: true

  @blank_lines ["\t", " \t", "  \t ", "\t\t", "\t# c", "  \t # c\td"]

  test "a blank or comment line can have tabs" do
    for {before, rest, loaded} <- [
          {"a:", "  b: 1", %{"a" => %{"b" => 1}}},
          {"a:", "  - 1", %{"a" => [1]}},
          {"a:", "  x", %{"a" => "x"}},
          {"a:", "b: 2", %{"a" => nil, "b" => 2}},
          {"a: \"x\"", "b: 2", %{"a" => "x", "b" => 2}},
          {"a: 'x'", "b: 2", %{"a" => "x", "b" => 2}},
          {"a: 1", "b: 2", %{"a" => 1, "b" => 2}},
          {"a: [1]", "b: 2", %{"a" => [1], "b" => 2}},
          {"a: {b: 1}", "c: 2", %{"a" => %{"b" => 1}, "c" => 2}},
          {"a: [1,", " 2]", %{"a" => [1, 2]}},
          {"a: !!str", "!!str b: 1", %{"a" => "", "b" => 1}},
          {"a: &x", "b: *x", %{"a" => nil, "b" => nil}},
          {"&x", "a: 1", %{"a" => 1}},
          {"- 'a'", "- b", ["a", "b"]},
          {"-", "  a", ["a"]},
          {"? a", ": b", %{"a" => "b"}},
          {"---", "a: 1", %{"a" => 1}},
          {"%YAML 1.2", "---\na: 1", %{"a" => 1}}
        ],
        blank <- @blank_lines,
        break <- ["\n", "\r\n"] do
      yaml = String.replace("#{before}\n#{blank}\n#{rest}\n", "\n", break)
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "such a line can be the first or last one" do
    for blank <- @blank_lines do
      assert Exyaml.loads("#{blank}\na: 1") == %{"a" => 1}
      assert Exyaml.loads("\uFEFF#{blank}\na: 1") == %{"a" => 1}
      assert Exyaml.loads("a: 'x'\n#{blank}") == %{"a" => "x"}
      assert Exyaml.loads("a: 'x'\n#{blank}\n") == %{"a" => "x"}
      assert Exyaml.loads(blank) == nil
      assert Exyaml.loads_all("a: 1\n...\n#{blank}\n---\nb: 1\n") == [%{"a" => 1}, %{"b" => 1}]
    end
  end

  test "tabs in text do not change" do
    for {yaml, loaded} <- [
          {"a: |\n  x\n  \t\n  y\n", %{"a" => "x\n\t\ny\n"}},
          {"a: |\n  x\n  \t# c\n  y\n", %{"a" => "x\n\t# c\ny\n"}},
          {"a: |\n  \t\n  y\n", %{"a" => "\t\ny\n"}},
          {"a: >-\n  x\n  \ty\n", %{"a" => "x\n\ty"}},
          {"- |2\n  \t\n", ["\t\n"]},
          {"a: x\n\t\n  y\n", %{"a" => "x\ny"}},
          {"a: 'x\n\t\n  y'\n", %{"a" => "x\ny"}},
          {"a: \"x\n\t# c\n  y\"\n", %{"a" => "x # c y"}},
          {"a: b\tc\n", %{"a" => "b\tc"}}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "a line with a tab and too little indentation in a block scalar is an error" do
    for {before, rest, spaces} <- [
          {"a: |", "b: 1", [0]},
          {"a: |\n  x", "b: 1", [0, 1]},
          {"a: |\n  x", "  y", [0, 1]},
          {"a: |2", "  y", [0, 1]},
          {"- >-\n  x\n", "- b", [0, 1]},
          {"a:\n  b: |", "  c: 1", [0, 1, 2]},
          {"a:\n  b: |\n    x", "  c: 1", [0, 1, 2, 3]},
          {"a:\n  b: >\n    x\n", "  c: 1", [0, 1, 2, 3]},
          {"a:\n  - |\n    x", "  - b: 1", [0, 1, 2, 3]},
          {"--- |\n  x", "...", [0, 1]},
          {"a:\n  b: |\n    x", "", [0, 1, 2, 3]}
        ],
        count <- spaces,
        blank <- ["\t", "\t ", "\t# c"],
        break <- ["\n", "\r\n"] do
      blank = String.duplicate(" ", count) <> blank
      yaml = String.replace("#{before}\n#{blank}\n#{rest}", "\n", break)
      line = length(String.split(before, "\n")) + 1
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Tab in the indentation of block text: line #{line}, col #{count + 1}"}
    end

    # 文字列が終わった後のコメントの行と、その後の行では、タブを使える
    assert Exyaml.loads("a: |\n  x\n# c\n\t\nb: 1\n") == %{"a" => "x\n", "b" => 1}
  end

  test "the positions of errors do not change" do
    for blank <- @blank_lines do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads("a: 'x'\n#{blank}\nb: ]\n") end
      assert Exception.message(error) =~ ~r/closing character.*: line 3, col 4$/
    end
  end

  # タブの後の内容と、読み込んだ値
  @contents [
    {"'a'", "a"},
    {"\"a\\tb\tc\"", "a\tb\tc"},
    {"[a, b]", ["a", "b"]},
    {"{a: 1}", %{"a" => 1}},
    {"{\"a\": 1}", %{"a" => 1}},
    {"&x 1", 1},
    {"&x [a]", ["a"]},
    {"!!str 1", "1"},
    {"!!str\t&x\t1", "1"},
    {"|\n    a\n    \tb", "a\n\tb\n"},
    {">-\n    a\n    b", "a b"},
    {"", nil},
    {"# c", nil},
    {"\n    b: 1", %{"b" => 1}},
    {"# c\n    - 1\n    - 2", [1, 2]},
    {"&x\n    b: 1", %{"b" => 1}},
    {"a", "a"},
    {"a\n    b", "a b"},
    {"-1", -1},
    {"-a", "-a"},
    {"?a", "?a"},
    {":a", ":a"}
  ]

  test "a tab after an indicator, or before a value, is a separator" do
    for {before, rest, wrap} <- [
          {"-", "", &[&1]},
          {"- a\n-", "- b", &["a", &1, "b"]},
          {"- 'a'\n-", "- b", &["a", &1, "b"]},
          {"- [a: 1]\n-", "- b", &[[%{"a" => 1}], &1, "b"]},
          {"- [[a: {b: 1}]]\n-", "- b", &[[[%{"a" => %{"b" => 1}}]], &1, "b"]},
          {"- -", "", &[[&1]]},
          {"a:\n  -", "b: 2", &%{"a" => [&1], "b" => 2}},
          {"a:\n-", "b: 2", &%{"a" => [&1], "b" => 2}},
          {"?", ": 2", &%{&1 => 2}},
          {"? a\n:", "? b", &%{"a" => &1, "b" => nil}},
          {"- ? a\n  :", "- b", &[%{"a" => &1}, "b"]},
          {"---\n-", "...", &[&1]},
          {"\uFEFF-", "", &[&1]},
          {"# c\n\uFEFF-", "", &[&1]},
          # 行の始め
          {"", "", & &1},
          {"---\n", "", & &1},
          {"a:\n ", "b: 2", &%{"a" => &1, "b" => 2}},
          {"-\n ", "- b", &[&1, "b"]},
          {"a:\n  b:\n   ", "c: 2", &%{"a" => %{"b" => &1}, "c" => 2}}
        ],
        {content, value} <- @contents,
        tab <- ["\t", " \t", "\t ", "\t\t"],
        break <- ["\n", "\r\n"] do
      yaml = String.replace("#{before}#{tab}#{content}\n#{rest}", "\n", break)
      assert {yaml, Exyaml.loads(yaml)} == {yaml, wrap.(value)}
    end

    assert Exyaml.loads("- &x 1\n-\t*x\n") == [1, 1]
    assert Exyaml.loads("-\t'a'") == ["a"]
    assert Exyaml.loads("\t[1]") == [1]
  end

  test "a tab before a key or another indicator is an error" do
    for {before, line, col} <- [
          {"-", 1, 2},
          {"- a\n- ", 2, 3},
          {"- [a: 1]\n-", 2, 2},
          {"\uFEFF-", 1, 2},
          # 入力の先頭ではないBOMは、列に数える
          {"# c\n\uFEFF", 2, 2},
          {"- -", 1, 4},
          {"?", 1, 2},
          {"? a\n:", 2, 2},
          {"", 1, 1},
          {"a:\n  ", 2, 3},
          {"a:\n", 2, 1},
          {"a: 'x'\n", 2, 1},
          {"a:\n  b: 'x'\n  ", 3, 3},
          # 前の行の、引用符のない文字列や「|」の文字列が終わる場合
          {"a:\n  b: x\n ", 3, 2},
          {"a:\n  - x\n ", 3, 2},
          {"a:\n  b: x\n    y\n  ", 4, 3},
          {"a: x\n", 2, 1},
          {"- x\n", 2, 1},
          {"a:\n  b: |\n    x\n ", 4, 2},
          {"a: |\n  x\n", 3, 1},
          # 前の行もタブで終わる場合
          {"-\t\n", 2, 1},
          {"?\t\n", 2, 1},
          {"? a\n:\t# c\n", 3, 1}
        ],
        content <- [
          "- b",
          "-",
          "? b",
          ": b",
          "b: 1",
          "b:",
          "-b: 1",
          "?b: 1",
          "'b': 1",
          "\"b\" : 1",
          "&x b: 1",
          "!!str b: 1",
          "[b]: 1",
          "{b: 1}: 1"
        ],
        tab <- ["\t", "\t\t", "\t "],
        ending <- ["", "\n", "\r\n"] do
      yaml = "#{before}#{tab}#{content}#{ending}"
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Tab in the indentation: line #{line}, col #{col}"}
    end

    # エイリアスのキー
    assert_raise Exyaml.ParseError, "Tab in the indentation: line 2, col 2", fn ->
      Exyaml.loads("- &x a\n-\t*x : 1")
    end

    # 値も、マップやリストの要素より深く、空白で字下げする必要がある
    for yaml <- [
          "a:\n\t'b'",
          "a:\n\t{b: 1}",
          "a:\n  b:\n \t[c]",
          "-\n\t&x b",
          "a:\n\tb",
          "-\t\n\tb",
          "a: x\n\ty"
        ] do
      assert_raise Exyaml.ParseError, ~r/^Tab in the indentation: /, fn -> Exyaml.loads(yaml) end
    end
  end

  test "a tab that ends text is an error even if the text before it is not valid by itself" do
    for {yaml, line, col} <- [
          {"a: !!binary aGVsb\n\tG8=", 2, 1},
          {"a: !!binary aGVsbG8=\n\tG8=", 2, 1},
          {"a: !!int x\n\t2", 2, 1},
          {"a: !!bool t\n\true", 2, 1},
          {"a: |\n  x\n \ty", 3, 2},
          {"a: >\n   x\n  \ty\n", 3, 3}
        ] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Tab in the indentation: line #{line}, col #{col}"}
    end

    assert Exyaml.loads("a: !!binary aGVsb\n \tG8=") == %{"a" => "hello"}
  end

  test "an invalid value after a tab is an error, as after a space" do
    for {content, message} <- [
          {"]", "The sequence closing character doesn't match any opening character"},
          {"}", "The mapping closing character doesn't match any opening character"},
          {",", "Flow collection entry not allowed outside any flow collection"},
          {"*x", "No anchor corresponds to alias \"x\""}
        ],
        {before, col} <- [{"-", 3}, {"", 2}] do
      yaml = "#{before}\t#{content}\n"
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end
      assert {yaml, Exception.message(error)} == {yaml, "#{message}: line 1, col #{col}"}
    end
  end

  test "tabs in other places do not change" do
    for {yaml, loaded} <- [
          {"a: x\n  -\t'b'\n", %{"a" => "x -\t'b'"}},
          {"a: x\n  \t'b'\n", %{"a" => "x 'b'"}},
          {"a: 'x\n  -\t[b]'\n", %{"a" => "x -\t[b]"}},
          {"a: |\n  -\t'b'\n  \t- c\n", %{"a" => "-\t'b'\n\t- c\n"}},
          {"a: [\n\t'b',\n\t{c: 1}]\n", %{"a" => ["b", %{"c" => 1}]}},
          {"a:\t'b'\n", %{"a" => "b"}},
          {"|\n\tx\n", "\tx\n"},
          {"a:\n  b: x\n \t\n  c: 1\n", %{"a" => %{"b" => "x", "c" => 1}}},
          {"a:\n  b: x\n \t# c\n  c: 1\n", %{"a" => %{"b" => "x", "c" => 1}}},
          # 文字列の続きの行
          {"a: x\n \ty\n", %{"a" => "x y"}},
          {"a:\n  b: x\n   \ty\n", %{"a" => %{"b" => "x y"}}},
          {"x\n\ty\n", "x y"},
          {"a: 'x\n\tb: 1'\n", %{"a" => "x b: 1"}},
          {"a:\n  b: \"x\n \tc: 1\"\n", %{"a" => %{"b" => "x c: 1"}}}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end
end
