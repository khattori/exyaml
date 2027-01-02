defmodule Exyaml.ColonAfterCommaTest do
  # フロー形式の「,」の後にある、「:」で始まる引用符のない文字列（#130）
  use ExUnit.Case, async: true

  defp check(cases) do
    for {yaml, loaded} <- cases,
        yaml <- [yaml, yaml <> "\n", String.replace(yaml, "\n", "\r\n")] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "an entry after a quoted entry can start with a colon" do
    check([
      {~S(["q", :x]), ["q", ":x"]},
      {~S(['q', :x, "r",:y, z]), ["q", ":x", "r", ":y", "z"]},
      {~S(["q",:x,:y,"r",:z,:w]), ["q", ":x", ":y", "r", ":z", ":w"]},
      {~S(["q", ::x, "r", :-1]), ["q", "::x", "r", ":-1"]},
      {~S(["q", :x y, "r"]), ["q", ":x y", "r"]},
      {~S(["q", :語, "語", :x]), ["q", ":語", "語", ":x"]},
      # YAMLの空白ではない文字
      {"[\"q\", :\u3000x, \"r\", :\u00A0y]", ["q", ":\u3000x", "r", ":\u00A0y"]},
      {~S(k: ["q",        :x]), %{"k" => ["q", ":x"]}},
      {"[\"q\",\t:x]", ["q", ":x"]},
      {~S([["q", :x], :y]), [["q", ":x"], ":y"]}
    ])
  end

  test "an entry after a flow collection can start with a colon" do
    check([
      {"[[a], :x]", [["a"], ":x"]},
      {"[{a: 1}, :x]", [%{"a" => 1}, ":x"]},
      {"[[], :x, {}, :y]", [[], ":x", %{}, ":y"]}
    ])
  end

  test "an entry after a pair in a list can start with a colon" do
    check([
      {"[a: 1, :x]", [%{"a" => 1}, ":x"]},
      {"[a: , :x: 1, :y]", [%{"a" => nil}, %{":x" => 1}, ":y"]},
      {"[: , :x]", [%{nil => nil}, ":x"]},
      {"[? a, :x]", [%{"a" => nil}, ":x"]},
      {"[a: !!str , :x]", [%{"a" => ""}, ":x"]}
    ])
  end

  test "a key after a quoted value or a flow collection can start with a colon" do
    check([
      {~S({a: "q", :x: b}), %{"a" => "q", ":x" => "b"}},
      {~S({a: "q", :x}), %{"a" => "q", ":x" => nil}},
      {"{a: [1], :x: b, c: {d: 1}, :y: 2}",
       %{"a" => [1], ":x" => "b", "c" => %{"d" => 1}, ":y" => 2}},
      {~S(["q", :x: b]), ["q", %{":x" => "b"}]},
      {~S([a: "q", :x: b]), [%{"a" => "q"}, %{":x" => "b"}]}
    ])
  end

  test "the text can be on a line after the comma" do
    check([
      {"[\"q\",\n  :x]", ["q", ":x"]},
      {"[\"q\",\n:x]", ["q", ":x"]},
      {"[\"q\", # c\n\n  :x\n  ]", ["q", ":x"]},
      {"[\"q\"\n  , :x]", ["q", ":x"]},
      {"- [\n  \"q\", :x]", [["q", ":x"]]},
      {"[\n\"q\", :x]", ["q", ":x"]},
      {"{\na: \"q\", :x: 1}", %{"a" => "q", ":x" => 1}},
      {"k: {\n  a: \"q\",\n  :x: 1,\n  :y: [2],\n  :z: 3\n  }",
       %{"k" => %{"a" => "q", ":x" => 1, ":y" => [2], ":z" => 3}}}
    ])
  end

  test "the text can be in a collection that has a tag" do
    check([
      {"k: !!seq\n  [!!str \"q\", :x]", %{"k" => ["q", ":x"]}},
      {"k: !!map\n  {a: !!str \"q\", :x: !!str 1}", %{"k" => %{"a" => "q", ":x" => "1"}}}
    ])
  end

  test "a colon after a key is still an indicator" do
    check([
      {~S({"q":x}), %{"q" => "x"}},
      {~S({a: "b", "q":x}), %{"a" => "b", "q" => "x"}},
      {~S({a: "b", "q" :x, [c]:y}), %{"a" => "b", "q" => "x", ["c"] => "y"}},
      {"{\"q\"\n  :x}", %{"q" => "x"}},
      {"{a: \"b\", \"q\"\n  :x}", %{"a" => "b", "q" => "x"}},
      {~S(["a", "q":x]), ["a", %{"q" => "x"}]},
      {~S({a: "b", ? "q" :x}), %{"a" => "b", "q" => "x"}},
      {"{a: \"b\", ? \"q\"\n  :x}", %{"a" => "b", "q" => "x"}},
      {~S({a: "b", ? [c]:x}), %{"a" => "b", ["c"] => "x"}}
    ])
  end

  test "a colon without text after a comma is still an empty key" do
    check([
      {~S(["q", : x]), ["q", %{nil => "x"}]},
      {~S({a: "q", : x}), %{"a" => "q", nil => "x"}},
      {~S(["q", :[x]]), ["q", %{nil => ["x"]}]},
      {~S(["q", :]), ["q", %{nil => nil}]}
    ])
  end

  test "a comma and a colon in other text are kept" do
    check([
      {~S(["a, :b", :x, 'c, :d']), ["a, :b", ":x", "c, :d"]},
      {~S("a, :b"), "a, :b"},
      {"a: b, :c", %{"a" => "b, :c"}},
      {"- |\n  \"a\", :b\n- c", ["\"a\", :b\n", "c"]}
    ])
  end
end
