defmodule Exyaml.EmptyAnchorTest do
  use ExUnit.Case, async: true

  test "an anchor of an empty value belongs to that value" do
    for {yaml, loaded} <- [
          {"a: &x\nb: *x\n", %{"a" => nil, "b" => nil}},
          {"a: &x\nb: 1\nc: *x\n", %{"a" => nil, "b" => 1, "c" => nil}},
          {"a: &x\r\nb: *x\r\n", %{"a" => nil, "b" => nil}},
          {"a: &x # c\nb: *x\n", %{"a" => nil, "b" => nil}},
          {"a: &x\n\n# c\nb: *x\n", %{"a" => nil, "b" => nil}},
          {"a:\n  &x\nb: *x\n", %{"a" => nil, "b" => nil}},
          {"a: &x\nb: &y 1\nc: [*x, *y]\n", %{"a" => nil, "b" => 1, "c" => [nil, 1]}},
          {"a: &x 1\nb: &x\nc: *x\n", %{"a" => 1, "b" => nil, "c" => nil}},
          {"k:\n  a: &x\nb: *x\n", %{"k" => %{"a" => nil}, "b" => nil}},
          {"- &x\n- *x\n", [nil, nil]},
          {"- - &x\n  - *x\n", [[nil, nil]]},
          {"- a: &x\n  b: *x\n", [%{"a" => nil, "b" => nil}]},
          {"? a\n: &x\nb: *x\n", %{"a" => nil, "b" => nil}},
          {"? &x\n: *x\n", %{nil => nil}},
          {"? &x\nb: 1\nc: *x\n", %{nil => nil, "b" => 1, "c" => nil}},
          {"&x : 1\nb: *x\n", %{nil => 1, "b" => nil}},
          {"[&x , *x]\n", [nil, nil]},
          {"{a: &x , b: *x}\n", %{"a" => nil, "b" => nil}},
          {"{a: &x, b: *x}\n", %{"a" => nil, "b" => nil}},
          {"a: &x", %{"a" => nil}}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "an anchor after a tag of an empty value belongs to that value" do
    for {yaml, loaded} <- [
          {"a: !!str &x\nb: *x\n", %{"a" => "", "b" => ""}},
          {"a: &x !!str\nb: *x\n", %{"a" => "", "b" => ""}},
          {"a: ! &x\nb: *x\n", %{"a" => "", "b" => ""}},
          {"a: !!str\n  &x\nb: *x\n", %{"a" => "", "b" => ""}},
          {"a:\n  !!str &x\nb: *x\n", %{"a" => "", "b" => ""}},
          {"- !!str &x\n- *x\n", ["", ""]},
          {"- !!str &x\n- a\n- *x\n", ["", "a", ""]},
          {"? !!str &x\n:\nb: *x\n", %{"" => nil, "b" => ""}},
          {"!!str &x : 1\nb: *x\n", %{"" => 1, "b" => ""}},
          {"a: 1\n!!str &x : 1\nb: *x\n", %{"a" => 1, "" => 1, "b" => ""}},
          {"[!!str &x , *x]\n", ["", ""]},
          {"{a: !!str &x , b: *x}\n", %{"a" => "", "b" => ""}},
          {"{!!str &x : 1, b: *x}\n", %{"" => 1, "b" => ""}},
          {"a: !!str &x", %{"a" => ""}}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "an anchor belongs to a value on the next line" do
    for {yaml, loaded} <- [
          {"a: &x\n  1\nb: *x\n", %{"a" => 1, "b" => 1}},
          {"a: !!str &x\n  1\nb: *x\n", %{"a" => "1", "b" => "1"}},
          {"a: &x\n  !!str 1\nb: *x\n", %{"a" => "1", "b" => "1"}},
          {"a: &x\n  b: 1\nc: *x\n", %{"a" => %{"b" => 1}, "c" => %{"b" => 1}}},
          {"a: &x\n- 1\nb: *x\n", %{"a" => [1], "b" => [1]}},
          {"a: &x\n  [1]\nb: *x\n", %{"a" => [1], "b" => [1]}},
          {"a: !!map &x\n  b: 1\nc: *x\n", %{"a" => %{"b" => 1}, "c" => %{"b" => 1}}},
          {"&x\na: &y\nb: *y\n", %{"a" => nil, "b" => nil}},
          {"&x a: 1\nb: *x\n", %{"a" => 1, "b" => "a"}},
          {"a: &x |\n  t\nb: *x\n", %{"a" => "t\n", "b" => "t\n"}},
          {"a: &x :b\nc: *x\n", %{"a" => ":b", "c" => ":b"}}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "text that looks like an anchor does not change" do
    for {yaml, loaded} <- [
          {"a: '&x'\nb: 1\n", %{"a" => "&x", "b" => 1}},
          {"a: \"&x\n  &y\"\nb: 1\n", %{"a" => "&x &y", "b" => 1}},
          {"a: 1 &x\nb: 1\n", %{"a" => "1 &x", "b" => 1}},
          {"a: |\n  &x\nb: 1\n", %{"a" => "&x\n", "b" => 1}},
          {"a: 1 # &x\nb: 1\n", %{"a" => 1, "b" => 1}}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "errors show the position of the anchor" do
    message = "Multiple anchor properties attached to one node: the last one will be used"

    for {yaml, position} <- [
          {"a: &x &y\nb: 1\n", "line 1, col 7"},
          {"b: 1\na: &x\n  &y\nb: 1\n", "line 3, col 3"},
          {"a: &x &y &z\n", "line 1, col 7"}
        ] do
      assert_raise Exyaml.ParseError, "#{message}: #{position}", fn -> Exyaml.loads(yaml) end
    end

    assert_raise Exyaml.ParseError, ~r/closing character.*: line 2, col 4$/, fn ->
      Exyaml.loads("a: &x\nb: ]\n")
    end
  end
end
