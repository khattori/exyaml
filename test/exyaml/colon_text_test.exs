defmodule Exyaml.ColonTextTest do
  # 「:[」のように、「:」の直後に括弧や「,」がある、引用符のない文字列（#76）
  use ExUnit.Case, async: true

  defp check(cases) do
    for {yaml, loaded} <- cases, break <- ["\n", "\r\n"] do
      yaml = String.replace(yaml, "\n", break)
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "a value can start with a colon and a bracket or a comma" do
    check([
      {"a: :[b]\n", %{"a" => ":[b]"}},
      {"a: :[b]", %{"a" => ":[b]"}},
      {"- :[a]\n- :{b}\n- :]\n- :}\n- :,\n", [":[a]", ":{b}", ":]", ":}", ":,"]},
      {":[a]\n", ":[a]"},
      {":[", ":["},
      {"- - :[a]\n", [[":[a]"]]},
      {"a: !!str :[b]\n", %{"a" => ":[b]"}},
      {"a: &x :[b]\nc: *x\n", %{"a" => ":[b]", "c" => ":[b]"}},
      {"a: :[b] # c\n", %{"a" => ":[b]"}},
      {"a:\t:[b]\n", %{"a" => ":[b]"}},
      {"k:\n- {a}\n- :[b]\nc: :[d]\n", %{"k" => [%{"a" => nil}, ":[b]"], "c" => ":[d]"}}
    ])

    assert Exyaml.loads_all("--- :[a]\n---\n:[b]\n") == [":[a]", ":[b]"]
  end

  test "a key can start with a colon and a bracket" do
    check([
      {":[a]: 1\n", %{":[a]" => 1}},
      {":[a]: :[b]\n", %{":[a]" => ":[b]"}},
      {"k: 1\n:[a]: 2\n", %{"k" => 1, ":[a]" => 2}},
      {"k:\n- a\n:[l]: 1\n", %{"k" => ["a"], ":[l]" => 1}},
      {"- :{a: 1}\n", [%{":{a" => "1}"}]},
      {"? :[a]\n", %{":[a]" => nil}},
      {"? :[a]\n: 1\n", %{":[a]" => 1}},
      {"? a\n:[b]: 1\n", %{"a" => nil, ":[b]" => 1}},
      {"k: |\n  t\n:[a]: 1\n", %{"k" => "t\n", ":[a]" => 1}},
      {"k:\n- |\n  t\n:[a]: 1\n", %{"k" => ["t\n"], ":[a]" => 1}},
      {"[a, :[b]]: :[c]\n", %{["a", %{nil => ["b"]}] => ":[c]"}},
      {"[a, :[b], {c: :[d]}: :[e]] : &x !!str :[f]\nk: :[g]\n",
       %{
         ["a", %{nil => ["b"]}, %{%{"c" => nil, nil => ["d"]} => nil, nil => ["e"]}] => ":[f]",
         "k" => ":[g]"
       }}
    ])
  end

  test "the line before can end with an empty value" do
    check([
      {"k:\n  {a}\nb: :[c]\n", %{"k" => %{"a" => nil}, "b" => ":[c]"}},
      {"k:\n- &x\nb: :[c]\n", %{"k" => [nil], "b" => ":[c]"}},
      {"k: !!str\n!!str b: :[c]\n", %{"k" => "", "b" => ":[c]"}},
      {"k:\n- {a}\n:[b : :[c]\n", %{"k" => [%{"a" => nil}], ":[b" => ":[c]"}},
      {"k:\n- {a}\n:[b]: 1\n", %{"k" => [%{"a" => nil}], ":[b]" => 1}},
      {"k:\n  [a: ]\n:[b]: :[c]\n", %{"k" => [%{"a" => nil}], ":[b]" => ":[c]"}}
    ])
  end

  test "the text can be on the line after the key or span several lines" do
    check([
      {"a:\n  :[b]\n", %{"a" => ":[b]"}},
      {"-\n  :[a]\n", [":[a]"]},
      {"? a\n: :[b]\n", %{"a" => ":[b]"}},
      {"a: :[b\n  c\n  :[d\n", %{"a" => ":[b c :[d"}},
      {"a:\n  b\n  :[c]\n", %{"a" => "b :[c]"}},
      {"!!str :[a]\n", ":[a]"}
    ])
  end

  test "a colon after a key or in a flow collection is still an indicator" do
    check([
      {"{\"a\":[b]}\n", %{"a" => ["b"]}},
      {"{a :[b]}\n", %{"a" => ["b"]}},
      {"- [a, :[b]]\n", [["a", %{nil => ["b"]}]]},
      {"{a,\n:[b]}\n", %{"a" => nil, nil => ["b"]}},
      {"\"a\":[b]\n", %{"a" => ["b"]}},
      {"\"a\" :[b]\n", %{"a" => ["b"]}},
      {"[a] :[b]\n", %{["a"] => ["b"]}},
      {"- &x a\n- *x :[b]\n", ["a", %{"a" => ["b"]}]},
      {"? a\n:[b]\n", %{"a" => ["b"]}}
    ])
  end

  test "a flow collection after a colon without a space is text if the line is a key" do
    check([
      {"? a\n:{b: 1}\n", %{"a" => nil, ":{b" => "1}"}},
      {"? a\n:[\"x: y\"]\n", %{"a" => nil, ":[\"x" => "y\"]"}},
      {"? a\n:[b]: :[c]\n", %{"a" => nil, ":[b]" => ":[c]"}}
    ])
  end

  test "a line that is not valid as text is still loaded with a colon as an indicator" do
    check([
      {"? a\n:{b: 1, c: 2}\n", %{"a" => %{"b" => 1, "c" => 2}}},
      {"? a\n:{b: 1}: 2\n", %{"a" => %{%{"b" => 1} => 2}}},
      {"? a\n:{b: 1, c: :[d]}\n", %{"a" => %{"b" => 1, "c" => nil, nil => ["d"]}}},
      {"a: 1\n:{b: 1, c: 2}\n", %{"a" => 1, nil => %{"b" => 1, "c" => 2}}},
      {"a:\n- {c}\n:{b: 1, c: 2}\n", %{"a" => [%{"c" => nil}], nil => %{"b" => 1, "c" => 2}}},
      {"a: 1\n:[b]\n", %{"a" => 1, nil => ["b"]}}
    ])
  end

  test "text that starts with a colon raises the same errors as other text" do
    for {yaml, message} <- [
          {"a:\n  :[b]\n  c: 1\n", "Key without \"? \" spans several lines: line 2, col 3"},
          {"&x :[b]\na: ", "Key without \"? \" spans several lines: line 1, col 1"},
          {"&x :[b]\n: a\n",
           "Unexpected or unsupported \":\" without a key on the same line: line 2, col 1"},
          {"a: !!map\n  :[b]\n", "Invalid mapping: line 2, col 3"},
          {"a: &x\n  &y :[b]\n",
           "Multiple anchor properties attached to one node: the last one will be used: line 2, col 3"},
          {"a: !!map\n  !!str :[b]\n",
           "Multiple tag properties attached to one node: the last one will be used: line 2, col 3"}
        ] do
      assert_raise Exyaml.ParseError, message, fn -> Exyaml.loads(yaml) end

      other = String.replace(yaml, ":[b]", "xxxx")
      assert_raise Exyaml.ParseError, message, fn -> Exyaml.loads(other) end
    end
  end

  test "brackets in text that starts with a colon can be closed on a later line" do
    check([{"a:\n  :{b: 1,\n   c}\n", %{"a" => %{":{b" => "1, c}"}}}])

    for yaml <- [
          "a: 1\n:{b: 1,\n  c: 2}\n",
          "a:\n  :{b: 1,\n   c: 2}\n",
          "? a\n:{b: 1,\n  c: 2}\n"
        ] do
      assert_raise Exyaml.ParseError, ~r/^Block mapping value not allowed here: line 3/, fn ->
        Exyaml.loads(yaml)
      end
    end

    message = "Expected sequence entry or mapping implicit key not found: line 3, col 3"
    assert_raise Exyaml.ParseError, message, fn -> Exyaml.loads("a:\n  :{b: 1,\n  c}\n") end
  end

  test "a long key can start with a colon and a bracket" do
    key = ":[" <> String.duplicate("z", 4_000_000) <> "]"
    assert Exyaml.loads("? a\n#{key}: 1\n") == %{"a" => nil, key => 1}
  end

  test "other text with a colon is not changed" do
    check([
      {"a :[b]\n", "a :[b]"},
      {"a: \"x\n  :[b]\"\n", %{"a" => "x :[b]"}},
      {"a: |\n  :[b]\n", %{"a" => ":[b]\n"}},
      {"a: xxxx\nb: :[c]\n", %{"a" => "xxxx", "b" => ":[c]"}},
      {"a: 1 # :[b]\n", %{"a" => 1}}
    ])
  end

  test "errors after the text show their own position" do
    for {yaml, message} <- [
          {"a: :[b: c]\n", "Block mapping value not allowed here: line 1, col 7"},
          {"a: :[b]\nc: *x\n", ~s(No anchor corresponds to alias "x": line 2, col 4)},
          {"k: 1\n- :[a]\n",
           ~s(Unexpected "yamerl_collection_start" token following a "yamerl_scalar" token: line 2, col 1)}
        ] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end
      assert {yaml, Exception.message(error)} == {yaml, message}
    end
  end
end
