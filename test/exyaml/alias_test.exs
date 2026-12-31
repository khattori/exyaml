defmodule Exyaml.AliasTest do
  # エイリアスの前後に、区切りなしで並ぶ値（#89）
  use ExUnit.Case, async: true

  test "an alias directly after another value is a ParseError" do
    for {yaml, line, col} <- [
          {"- &x 1\n- [*x *x]", 2, 7},
          {"- &x 1\n- [*x, *x\n  *x]", 3, 3},
          {"- &x 1\n- *x *x", 2, 6},
          {"- &x 1\n- 'b' *x", 2, 7},
          {"- &x 1\n- 'b'\n  *x", 3, 3},
          {"- &x 1\n- [1] *x", 2, 7},
          {"- &x 1\n- {a: 1} *x", 2, 10},
          {"- &x 1\n- [[*x] *x]", 2, 9},
          {"- &x 1\n- ['b' &y *x]", 2, 11},
          {"- &x 1\n- ['b' !!str *x]", 2, 14},
          {"- &x 1\n- {a: *x *x}", 2, 10},
          {"- &x 1\n- {'a' *x : 1}", 2, 8},
          {"a: &x 1\nb: 'c' *x", 2, 8}
        ] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Unexpected alias \"x\": line #{line}, col #{col}"}
    end
  end

  test "a value directly after an alias is a ParseError" do
    for {yaml, line, col} <- [
          {"- &x 1\n- *x 'b'", 2, 6},
          {"- &x 1\n- *x\n  b", 3, 3},
          {"- &x 1\n- [*x b]", 2, 7},
          {"- &x 1\n- *x [2]", 2, 6},
          {"- &x 1\n- *x {a: 2}", 2, 6},
          {"- &x 1\n- *x\n  b: 2", 3, 3},
          {"- &x 1\n- *x\n  - 2", 3, 3},
          {"- &x 1\n- [*x &y 'b']", 2, 10},
          {"- &x 1\n- ? *x 'b'\n  : 1", 2, 8},
          {"a: &x 1\nb: *x\n  c", 3, 3}
        ] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Unexpected value after alias \"x\": line #{line}, col #{col}"}
    end
  end

  test "separated aliases are loaded" do
    for {yaml, loaded} <- [
          {"- &x 1\n- [*x, *x]", [1, [1, 1]]},
          {"- &x 1\n- *x\n- b\n- *x", [1, 1, "b", 1]},
          {"- &x 1\n- [*x : 2, 'b', *x]", [1, [%{1 => 2}, "b", 1]]},
          {"- &x 1\n- {*x : 2, a: *x}", [1, %{1 => 2, "a" => 1}]},
          {"- &x 1\n- ? *x\n  : *x", [1, %{1 => 1}]},
          {"- &x 1\n- !!set\n  ? *x\n  ? b", [1, MapSet.new([1, "b"])]},
          {"- &x [1]\n- - *x\n- *x", [[1], [[1]], [1]]},
          {"a: &x 1\nb: *x\nc:\n  - *x\nd: [2]", %{"a" => 1, "b" => 1, "c" => [1], "d" => [2]}}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end

    assert Exyaml.loads_all("- &x 1\n- *x\n---\nb") == [[1, 1], "b"]
  end
end
