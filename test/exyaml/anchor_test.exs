defmodule Exyaml.AnchorTest do
  use ExUnit.Case

  test "an alias of a flow collection has the value of the collection" do
    for {flow, value} <- [
          {"{id: 1}", %{"id" => 1}},
          {"[1, 2]", [1, 2]},
          {"{}", %{}},
          {"[]", []},
          {"[[1], {a: [b]}]", [[1], %{"a" => ["b"]}]},
          {"!!set {a}", MapSet.new(["a"])},
          {"!<tag:yaml.org,2002:seq> [1]", [1]},
          {"{\n  id: 1\n  }", %{"id" => 1}}
        ],
        space <- [" ", "   ", "\t"] do
      node = "&x#{space}#{flow}"
      assert Exyaml.loads("a: #{node}\nb: *x\n") == %{"a" => value, "b" => value}
      assert Exyaml.loads("- #{node}\n- *x") == [value, value]
      assert Exyaml.loads("[#{node}, *x]") == [value, value]
      assert Exyaml.loads("é: {ü: #{node}, b: *x}") == %{"é" => %{"ü" => value, "b" => value}}
      assert "--- #{node}\n---\n#{node}" |> Exyaml.loads_all() |> Enum.to_list() == [value, value]
    end

    assert Exyaml.loads("a: !!set &x {a}\nb: *x") ==
             %{"a" => MapSet.new(["a"]), "b" => MapSet.new(["a"])}
  end

  test "several anchors in a line" do
    assert Exyaml.loads("[&x [&y {a: &z 1}, &w []], *x, *y, *z, *w]") ==
             [[%{"a" => 1}, []], [%{"a" => 1}, []], %{"a" => 1}, 1, []]

    assert Exyaml.loads("&x [&y a, *y]") == ["a", "a"]
    assert Exyaml.loads("--- [&x [1], *x]") == [[1], [1]]
  end

  test "anchors after a byte order mark or a quoted key" do
    bom = "\uFEFF"

    assert Exyaml.loads(bom <> "a: &x {b: 1}\nc: *x") == %{"a" => %{"b" => 1}, "c" => %{"b" => 1}}
    assert Exyaml.loads(bom <> "[&x [1], &y [2], *x, *y]") == [[1], [2], [1], [2]]

    for key <- ["a &b !", "a &b !c", "a&b", "&", "&x [", "é &b !<c"] do
      assert Exyaml.loads(~s({"#{key}":&x [1], c: *x})) == %{key => [1], "c" => [1]}
    end
  end

  test "an alias has the value of the last anchor with its name" do
    for {yaml, loaded} <- [
          {"- &x 1\n- *x\n- &x 2\n- *x", [1, 1, 2, 2]},
          {"- &x [&x 1, *x]\n- *x", [[1, 1], 1]},
          {"- &x\n  [&x 1, 2]\n- *x", [[1, 2], 1]},
          {"- &x\n  a: &x 1\n  b: *x\n- *x", [%{"a" => 1, "b" => 1}, 1]},
          {"- &x [&x [&x 1], *x]\n- *x", [[[1], 1], 1]},
          {"- &x {&x a: 1}\n- *x\n- &x [2]\n- *x", [%{"a" => 1}, "a", [2], [2]]}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end

    # names are not shared between documents
    assert_raise Exyaml.ParseError, fn -> Exyaml.loads_all("&x 1\n---\n*x\n") end
  end

  test "a collection that contains itself raises a ParseError" do
    for yaml <- [
          "&x [1, *x]",
          "&x\n[1, *x]",
          "a: &x {b: [*x]}",
          "a: &x 1\nb: &x [2, *x]",
          "a: &x 1\nb: &x\n  - *x"
        ] do
      assert_raise Exyaml.ParseError, ~r/^No anchor corresponds to alias "x": /, fn ->
        Exyaml.loads(yaml)
      end
    end
  end

  test "flow collections with anchors as keys" do
    assert Exyaml.loads("&x [1]: a\nb: *x") == %{[1] => "a", "b" => [1]}
    assert Exyaml.loads("{&x [1]: a, b: *x}") == %{[1] => "a", "b" => [1]}
    assert Exyaml.loads("[&x {a: 1}: 2, *x]") == [%{%{"a" => 1} => 2}, %{"a" => 1}]
    assert Exyaml.loads("? &x [1]\n: *x") == %{[1] => [1]}
  end

  test "other anchors are not changed" do
    assert Exyaml.loads("a: &x\n  b: 1\nc: *x") == %{"a" => %{"b" => 1}, "c" => %{"b" => 1}}
    assert Exyaml.loads("&x a: 1\nb: *x") == %{"a" => 1, "b" => "a"}
    assert Exyaml.loads("a: &x '&y {'\nb: *x") == %{"a" => "&y {", "b" => "&y {"}
    assert Exyaml.loads("a: &x b &x [\nb: *x") == %{"a" => "b &x [", "b" => "b &x ["}
    assert Exyaml.loads("a: &x b # &x [\nb: *x") == %{"a" => "b", "b" => "b"}
    assert Exyaml.loads("a: &x |\n  &x [1]\nb: *x") == %{"a" => "&x [1]\n", "b" => "&x [1]\n"}
    assert Exyaml.loads("a: \"&x [1] &y {b}\"") == %{"a" => "&x [1] &y {b}"}
  end

  test "the positions of errors are not changed" do
    for {yaml, position} <- [
          {"a: &x {b: 1} ]", "line 1, col 14"},
          {"a: &x {b: 1}\nb: ]", "line 2, col 4"},
          {"[&x [é, &y {b: 1}], *z]", "line 1, col 21"},
          {"&x &y [1]", "line 1, col 4"},
          {"&x\n&y [1]", "line 2, col 1"},
          {"a: &x [1", "line 1, col 9"}
        ] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end
      assert {yaml, Exception.message(error)} |> inspect() =~ position <> "\""
    end
  end
end
