defmodule Exyaml.PendingTagTest do
  # 前のタグが値に付く前に、次のタグを読む場合（#116）
  use ExUnit.Case, async: true

  defp check(cases) do
    for {yaml, loaded} <- cases,
        yaml <- [yaml, yaml <> "\n", String.replace(yaml, "\n", "\r\n")] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "a flow collection on the line after its tag can have tags inside" do
    check([
      {"k: !!map\n  {a: !!str b}", %{"k" => %{"a" => "b"}}},
      {"k: !!map\n  {!!str 1: 2}", %{"k" => %{"1" => 2}}},
      {"k: !!map\n  {a: {b: !!str 1}, c: !!str 2}",
       %{"k" => %{"a" => %{"b" => "1"}, "c" => "2"}}},
      {"k: !!seq\n  [!!str 1, !!str 2]\nl: 1", %{"k" => ["1", "2"], "l" => 1}},
      {"k: !!seq\n  [\n  !!str 1,\n  !!str 2\n  ]", %{"k" => ["1", "2"]}},
      {"k: !!seq # c\n\n  [!!seq [!!str 1], ! 2]", %{"k" => [["1"], "2"]}},
      {"k: !!set\n  {!!str 1, !!str 2}", %{"k" => MapSet.new(["1", "2"])}},
      {"k: !!omap\n  [a: !!str 1]", %{"k" => [{"a", "1"}]}},
      {"- !!map\n  {a: !!str 1}\n- b", [%{"a" => "1"}, "b"]},
      {"!!map\n{a: !!str 1}", %{"a" => "1"}},
      {"--- !!map\n{a: !!str 1}", %{"a" => "1"}},
      {"k: {l: !!seq\n  [!!str 1]}", %{"k" => %{"l" => ["1"]}}}
    ])
  end

  test "a tag before a key that is a flow collection belongs to the mapping" do
    check([
      {"k: !!map\n  [a]: !!str 1", %{"k" => %{["a"] => "1"}}},
      {"k: !!map\n  [!!str 1]: !!str 2", %{"k" => %{["1"] => "2"}}},
      {"k: !!map\n  {a: !!str 1}: 2\nl: 1", %{"k" => %{%{"a" => "1"} => 2}, "l" => 1}}
    ])
  end

  test "a key with tags inside can follow an empty value with a tag" do
    check([
      {"k: {a: !!str , !!seq [!!str 1]: 2}", %{"k" => %{"a" => "", ["1"] => 2}}},
      {"k: {a: !!str , [!!str 1]: 2}", %{"k" => %{"a" => "", ["1"] => 2}}},
      {"k: {a: !!str , {b: !!str 1, c: !!str 2}: 3}",
       %{"k" => %{"a" => "", %{"b" => "1", "c" => "2"} => 3}}},
      {"k: {a: !!str , [!!str , !!str 1]: !!str }", %{"k" => %{"a" => "", ["", "1"] => ""}}},
      {"k: [!!str , [!!str 1]: 2]", %{"k" => ["", %{["1"] => 2}]}}
    ])
  end

  test "there can be a line break between the anchor and the tag of a key" do
    check([
      {"k: {a: !!str , &y\n  !!str 1: *y}", %{"k" => %{"a" => "", "1" => "1"}}},
      {"k: {a: !!str , &y # c\n  !!seq [!!str 1]: *y}", %{"k" => %{"a" => "", ["1"] => ["1"]}}}
    ])
  end

  test "anchors belong to the same values as without tags" do
    check([
      {"k: &x !!map\n  {a: &y !!str 1, b: *y}\nl: *x",
       %{"k" => %{"a" => "1", "b" => "1"}, "l" => %{"a" => "1", "b" => "1"}}},
      {"k: !!seq &x\n  [!!str &y 1, *y]\nl: *x", %{"k" => ["1", "1"], "l" => ["1", "1"]}}
    ])
  end

  test "short tags and tags at the end of the input are loaded" do
    # yamerl 0.10.0は、末尾の数文字を、入力が終わったときにまとめて処理する
    check([
      {"!!seq\n[!]", [""]},
      {"!!seq\n[! ]", [""]},
      {"!!seq\n[[! ]]", [[""]]},
      {"!!seq\n[{! }]", [%{"" => nil}]},
      {"!!seq\n[! 1]", ["1"]},
      {"!!seq\n[1, !!str ]", [1, ""]}
    ])
  end

  test "\"!\" in text is not a tag" do
    check([
      {"k: !!map\n  {a: !!str b!c !d, e: \"!f !!g\", h: '!!i'}",
       %{"k" => %{"a" => "b!c !d", "e" => "!f !!g", "h" => "!!i"}}},
      {"k: !!seq\n  [!!str 語!語 # !!str\n  , 語!]", %{"k" => ["語!語", "語!"]}}
    ])
  end

  test "many tags are loaded" do
    texts = Enum.map(1..300, &to_string/1)
    items = Enum.map_join(texts, ", ", &"!!str #{&1}")

    check([
      {"k: !!seq\n  [#{items}]", %{"k" => texts}},
      {"k: {a: !!str , [#{items}]: 1}", %{"k" => %{"a" => "", texts => 1}}}
    ])
  end

  test "two tags of one value are still an error" do
    for {yaml, position} <- [
          {"!!str !!str a", "line 1, col 7"},
          {"k: !!map\n  !!map {a: 1}", "line 2, col 3"},
          {"k: !!map\n  {a: !!str !!str b}", "line 2, col 13"},
          {"k: !!seq\n  [!!str 1, ! ! ]", "line 2, col 15"},
          {"k: {a: !!str , !!seq\n  !!seq [b]: 1}", "line 2, col 3"},
          {"k: !!map\n  {a: !!str &x !!str b}", "line 2, col 16"}
        ],
        yaml <- [yaml, yaml <> "\n"] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end
      message = Exception.message(error)
      assert {yaml, message =~ ~r/^Multiple tag properties.*: #{position}$/} == {yaml, true}
    end
  end

  test "empty entries after a tag on the same line are still an error" do
    for {yaml, position} <- [
          {"k: !!seq\n  [!!str a,, b]", "line 2, col 12"},
          {"k: !!seq\n  [!!str a, 1, , c]", "line 2, col 16"},
          {"k: !!seq\n  [a, , !!str b]", "line 2, col 7"},
          {"k: !!seq\n  [, !!str a]", "line 2, col 4"},
          {"k: {a: !!str , [!!str b, , c]: 1}", "line 1, col 26"}
        ],
        yaml <- [yaml, yaml <> "\n"] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Empty flow collection entry not allowed: #{position}"}
    end
  end

  test "errors after the tags show their position" do
    for {yaml, message} <- [
          {"k: !!map\n  {a: !!str b", "Unfinished flow collection: line 2, col 14"},
          {"!!seq\n[1, !", "Unfinished flow collection: line 2, col 6"},
          {"!!seq\n[1, ! ", "Unfinished flow collection: line 2, col 6"},
          {"!!map\n{a: ! b", "Unfinished flow collection: line 2, col 8"},
          {"k: !!map\n  {a: !!int b}", "Invalid integer: line 2, col 13"},
          {"k: !!seq\n  [!!str 1, *y]", "No anchor corresponds to alias \"y\": line 2, col 13"},
          {"a: !!str\nb\n!!str c: 1", "implicit key not found: line 2, col 1"}
        ] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end
      assert {yaml, String.ends_with?(Exception.message(error), message)} == {yaml, true}
    end
  end
end
