defmodule Exyaml.MultiLineKeyTest do
  # 複数行にわたるキー（#100）
  use ExUnit.Case, async: true

  test "a key without ? that spans several lines is an error" do
    for {yaml, line, col} <- [
          {"name\nage: 3", 1, 1},
          {"name\nage:", 1, 1},
          {"a: 1\nb\n c: 2", 2, 1},
          {"- x\n  y: 1", 1, 3},
          {"- x\n \ty: 1", 1, 3},
          {"a:\n  b\n  c: 1\nd: 2", 2, 3},
          {"? a\n  b: 1", 1, 3},
          {"? a\n: b\n  c: 1", 2, 3},
          {"'x\n y': 1", 1, 1},
          {"\"x\n\n y\" : 1", 1, 1},
          {"&x a\nb: 1", 1, 1},
          {"!!str a\n  b: 1", 1, 1},
          {"[a,\n b]: 1", 1, 1},
          {"{a: 1,\n b: 2}: 1", 1, 1},
          {"? 'a\nb': 1", 1, 3},
          {"- !!str v\n  !!str : 1", 1, 3},
          # 同じ行の、後のエラーより先に示す
          {"x\ny: ]", 1, 1},
          {"x\ny: {a]", 1, 1},
          {"x\ny: \"\\q\"", 1, 1},
          {"x\ny: \"\\x0g\"", 1, 1},
          {"x\ny: \f", 1, 1},
          {"c: [1\nd: }", 1, 5},
          {"[[a\n]:]\nz: 1", 1, 2},
          # 「[」の中の組
          {"[a\n b: 1]", 1, 2},
          {"[a\n b:\n 1]", 1, 2},
          {"[c, \"a\n b\": 1, d]", 1, 5},
          {"[[a,\n b]: 1]", 1, 2},
          {"[!!str\nb: c]", 1, 2},
          {"[{a\n}: 1]", 1, 2},
          {"[\"a\n\":1]", 1, 2},
          {"[x: {a\n b: 1}, c\n d: 1]", 2, 9},
          {"{c: [a\n b: 1]}", 1, 6},
          {"{c\n d: [a\n b: 1]}", 2, 6}
        ],
        rest <- ["", "\n", "\n---\na: 1", "\n...\n"],
        break <- ["\n", "\r\n"] do
      yaml = String.replace(yaml <> rest, "\n", break)
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads_all(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Key without \"? \" spans several lines: line #{line}, col #{col}"}
    end
  end

  test "other keys and values can span several lines" do
    for {yaml, loaded} <- [
          {"? x\n  y\n: 1", %{"x y" => 1}},
          {"? 'x\n  y'\n: 1", %{"x y" => 1}},
          {"? [a,\n  b]\n: 1", %{["a", "b"] => 1}},
          {"? |\n  a\n  b\n: 1", %{"a\nb\n" => 1}},
          {"&x\na: 1", %{"a" => 1}},
          {"a: x\n  y\nb: 1", %{"a" => "x y", "b" => 1}},
          {"a: 'x\n  y'\nb: 1", %{"a" => "x y", "b" => 1}},
          {"a: [1,\n  2]\nb: 1", %{"a" => [1, 2], "b" => 1}},
          {"a\n\nb", "a\nb"},
          # 「{」の中
          {"{a\n b: 1}", %{"a b" => 1}},
          {"{a\n b:\n 1, c: 2}", %{"a b" => 1, "c" => 2}},
          {"{\"a\n b\": 1}", %{"a b" => 1}},
          {"{\"a\n b\":1}", %{"a b" => 1}},
          {"{[a,\n b]: 1}", %{["a", "b"] => 1}},
          {"{[a\n]: 1}", %{["a"] => 1}},
          {"{\"a\n\":1}", %{"a " => 1}},
          {"[{a\n b: 1}]", [%{"a b" => 1}]},
          # すぐ後に、アンカーやタグがある場合
          {"{\"a\n b\":&x\n  1}", %{"a b" => 1}},
          {"{\"a\n b\":&x}", %{"a b" => nil}},
          {"{[\n]:&x\n [1]}", %{[] => [1]}},
          {"{a\n b,&x\n c: 1}", %{"a b" => nil, "c" => 1}},
          {"{\"a\n b\":!!str\n 1}", %{"a b" => "1"}},
          {"k:\n- {[\n]:}\nl: 1", %{"k" => [%{[] => nil}], "l" => 1}},
          {"[? a\n b\n : 1]", [%{"a b" => 1}]},
          {"[a:\n 1]", [%{"a" => 1}]},
          {"{\n\"a\": 1,\n\"b\":\n2\n}", %{"a" => 1, "b" => 2}}
        ],
        rest <- ["", "\n"] do
      assert {yaml, Exyaml.loads(yaml <> rest)} == {yaml, loaded}
    end

    # yamerlは、1024文字を超えるキーにも、同じ名前の警告を出す
    long = String.duplicate("a", 2000)
    assert Exyaml.loads(long <> ": 1") == %{long => 1}
  end

  test "a key inside {...} that spans several lines does not hide other errors" do
    for {yaml, message} <- [
          {"!!str {\"\n\",}\n!!str l:", "Invalid string: line 1, col 7"},
          {"{{a\n}:}\n&r l: 1", "Unexpected anchor \"r\" after a value: line 3, col 1"}
        ] do
      assert_raise Exyaml.ParseError, message, fn -> Exyaml.loads(yaml) end
    end
  end
end
