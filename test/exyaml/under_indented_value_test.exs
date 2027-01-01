defmodule Exyaml.UnderIndentedValueTest do
  # キーと同じ深さにある、「:」のない行（#102）
  use ExUnit.Case, async: true

  test "a value that is not indented more than its key is an error" do
    for {yaml, line, col} <- [
          {"a:\nb\nc: 1", 2, 1},
          {"a:\nb\nc:\n  d: 1", 2, 1},
          {"a:\nb\nc:\nd:", 2, 1},
          {"a:\nb\n\n# c\nc: 1", 2, 1},
          {"a: # c\n\nlong value\nc: 1", 3, 1},
          {"a:\n'b'\nc: 1", 2, 1},
          {"a:\n\"b\n c\"\nd: 1", 2, 1},
          {"a:\n[1]\nc: 1", 2, 1},
          {"a:\n[1,\n 2]\nc: 1", 2, 1},
          {"a:\n{\n}\nc: 1", 2, 1},
          {"a: &x\nb\nc: 1", 2, 1},
          {"a: !!str\nb\nc: 1", 2, 1},
          {"a:\n&x b\nc: 1", 2, 1},
          {"a:\n!!str b\nc: 1", 2, 1},
          {"&y a:\n*y\nc: 1", 2, 1},
          {"a:\nb\n? c", 2, 1},
          {"a:\nb\n&x c: 1", 2, 1},
          {"a:\nb\n!!str c: 1", 2, 1},
          {"a:\nb\n'c': 1", 2, 1},
          {"a:\nb\n[c]: 1", 2, 1},
          {"k:\n  a:\n  b\n  c: 1", 3, 3},
          {"k:\n  a:\n  b\nc: 1", 3, 3},
          {"- a:\n  b\n  c: 1", 2, 3},
          {"- a:\n  b\n- c", 2, 3},
          {"k:\n -\n b\nc: 1", 3, 2},
          {"-\nb\n- c", 2, 1},
          {"? a\n:\nb\nc: 1", 3, 1},
          {"a:\nb\n: 1", 2, 1},
          {"? a\n:\nb\n: 1", 3, 1},
          {"a:\n&x\nb: 1", 2, 1},
          {"a:\nb\nc", 2, 1},
          {"?\nb\nc", 2, 1},
          {"a:\nb\n:\nc: 1", 2, 1},
          # 「? 」のキー
          {"a:\n  ?\n  b\n: 2", 3, 3},
          {"k:\n  ?\n  b\n:\nc: 1", 3, 3},
          {"?\nb\nc: 1", 2, 1},
          {"?\n'b'\n&x c:", 2, 1},
          {"a:\n  ?\n  b\nc: 2", 3, 3},
          {"a:\n  ?\n  b\n  c: 2", 3, 3},
          # タグやアンカーだけの行。その後の値の字下げは関係ない
          {"a:\n!!map\n  b: 1", 2, 1},
          {"a:\n&x\n  b: 1\nc: 2", 2, 1}
        ],
        rest <- ["", "\n", "\n---\na: 1"],
        break <- ["\n", "\r\n"] do
      yaml = String.replace(yaml <> rest, "\n", break)
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads_all(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml,
                "Expected sequence entry or mapping implicit key not found: line #{line}, col #{col}"}
    end
  end

  test "other errors on the line where the value ends are shown" do
    assert_raise Exyaml.ParseError, "Unfinished flow collection: line 4, col 2", fn ->
      Exyaml.loads("-\n'b\n'{c\nd")
    end

    # 引用符の中の、不正な文字
    for {yaml, col} <- [{"?\n'b\nlong text\f'\n: 1", 10}, {"?\n'b\n\f'\n: 1", 1}] do
      assert_raise Exyaml.ParseError, "Invalid character found: line 3, col #{col}", fn ->
        Exyaml.loads(yaml)
      end
    end
  end

  test "other values can be on the next line" do
    for {yaml, loaded} <- [
          {"a:\n b\nc: 1", %{"a" => "b", "c" => 1}},
          {"a:\n b\n c\nd: 1", %{"a" => "b c", "d" => 1}},
          {"a:\n- b\nc: 1", %{"a" => ["b"], "c" => 1}},
          {"a:\n-\n  b\nc: 1", %{"a" => ["b"], "c" => 1}},
          {"a:\nb: 1", %{"a" => nil, "b" => 1}},
          {"a:\nb:\nc:", %{"a" => nil, "b" => nil, "c" => nil}},
          {"a:\n'b' : 1\nc: 1", %{"a" => nil, "b" => 1, "c" => 1}},
          {"a:\n[b]: 1\nc: 1", %{"a" => nil, ["b"] => 1, "c" => 1}},
          {"a:\n&x b: 1\nc: *x", %{"a" => nil, "b" => 1, "c" => "b"}},
          {"a:\n? b\n: 1\nc: 1", %{"a" => nil, "b" => 1, "c" => 1}},
          {"a: [1,\n2]\nc: 1", %{"a" => [1, 2], "c" => 1}},
          {"a: 'b\nc'\nd: 1", %{"a" => "b c", "d" => 1}},
          {"a: {\nb: 1\n}\nc: 1", %{"a" => %{"b" => 1}, "c" => 1}},
          {"a: |\n b\nc: 1", %{"a" => "b\n", "c" => 1}},
          # 「? 」のキーは、字下げが足りなくても、今までどおり読む
          {"?\nb\n: 1\nc: 2", %{"b" => 1, "c" => 2}},
          {"?\n[b]\n:\n  1", %{["b"] => 1}},
          {"k:\n  ?\n  b\n  : 1\nc: 2", %{"k" => %{"b" => 1}, "c" => 2}},
          {"a: !!map\n  b: 1", %{"a" => %{"b" => 1}}},
          {"a:\n  !!map\n  b: 1", %{"a" => %{"b" => 1}}},
          # libyamlも受け入れる
          {"a:\n|\n b\nc: 1", %{"a" => "b\n", "c" => 1}},
          {"a\n...\nb", ["a", "b"]},
          {"a\n--- b\n--- c", ["a", "b", "c"]}
        ],
        rest <- ["", "\n"] do
      docs = if String.contains?(yaml, ["...", "---"]), do: loaded, else: [loaded]
      assert {yaml, Exyaml.loads_all(yaml <> rest)} == {yaml, docs}
    end
  end
end
