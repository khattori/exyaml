defmodule Exyaml.TabTest do
  # タブを含む、空白だけの行（#87）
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
end
