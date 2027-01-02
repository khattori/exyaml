defmodule Exyaml.ExplicitKeyInFlowListTest do
  # 「[? a]」のように、リストの中の、値のない「? 」のキー（#116）
  use ExUnit.Case, async: true

  @a %{"a" => nil}

  defp check(cases) do
    for {items, loaded} <- cases,
        {yaml, loaded} <- [
          {"[#{items}]", loaded},
          {"k: [#{items}]", %{"k" => loaded}},
          {"- [#{items}]\n- b\n", [loaded, "b"]},
          {"k:\n  [#{items}]\nl: 1", %{"k" => loaded, "l" => 1}},
          {"{k: [#{items}], l: 1}", %{"k" => loaded, "l" => 1}},
          {"[[#{items}], {b}]", [loaded, %{"b" => nil}]}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "a key without a value can be in a list" do
    check([
      {"? a", [@a]},
      {"? a,", [@a]},
      {"? a, b", [@a, "b"]},
      {"b, ? a", ["b", @a]},
      {"? a, ? b", [@a, %{"b" => nil}]},
      {"? a, b: 1", [@a, %{"b" => 1}]},
      {"{c}, ? a, b: 1", [%{"c" => nil}, @a, %{"b" => 1}]},
      {"?\n    a\n    , b", [@a, "b"]},
      {"? a # c\n    ", [@a]},
      {"? \"a\"", [@a]},
      {"? !!str 1", [%{"1" => nil}]}
    ])
  end

  test "the key can be empty or a collection" do
    check([
      {"? ", [%{nil => nil}]},
      {"? , b", [%{nil => nil}, "b"]},
      {"? !!str ", [%{"" => nil}]},
      {"? {a: 1}", [%{%{"a" => 1} => nil}]},
      {"? {a}", [%{@a => nil}]},
      {"? [a, b]", [%{["a", "b"] => nil}]},
      {"? [? a]", [%{[@a] => nil}]},
      {"? {b: [? a]}", [%{%{"b" => [@a]} => nil}]}
    ])
  end

  test "anchors and aliases of the key are kept" do
    check([
      {"? &x a, *x", [@a, "a"]},
      {"&x a, ? *x ", ["a", @a]},
      {"? &x , *x", [%{nil => nil}, nil]},
      {"? &x [? a], *x", [%{[@a] => nil}, [@a]]}
    ])

    assert Exyaml.loads("k: &x [? a]\nl: *x") == %{"k" => [@a], "l" => [@a]}
  end

  test "keys with a value do not change" do
    check([
      {"? a : 1", [%{"a" => 1}]},
      {"? a : ", [@a]},
      {"? a : 1, ? b", [%{"a" => 1}, %{"b" => nil}]},
      {"?a", ["?a"]}
    ])

    assert Exyaml.loads("{? a, b: [? c], ? d : 1}") ==
             %{"a" => nil, "b" => [%{"c" => nil}], "d" => 1}
  end

  test "invalid input is still an error" do
    for {yaml, position} <- [
          {"[? a", "line 1, col 5"},
          {"[? a}", "line 1, col 5"},
          {"[? ? a]", "line 1, col 4"},
          {"[? \"a\" ? b]", "line 1, col 8"},
          {"[? \"a\" b]", "line 1, col 8"},
          {"!!omap [? a", "line 1, col 12"},
          # 値の後に、カンマを挟まずに「? 」がある
          {"[a: \"x\" ? b, c]", "line 1, col 9"},
          {"[a: [x] ? b]", "line 1, col 9"},
          {"[a: ? b]", "line 1, col 5"},
          {"[a: ? ]", "line 1, col 5"},
          {"[? a : ? b]", "line 1, col 8"},
          {"[? a : \"x\" ? b]", "line 1, col 12"}
        ] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end
      assert {yaml, String.ends_with?(Exception.message(error), ": " <> position)} == {yaml, true}
    end
  end
end
