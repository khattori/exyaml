defmodule Exyaml.CollectionTest do
  use ExUnit.Case

  defp round_trip(data), do: data |> Exyaml.dumps() |> Exyaml.loads()

  describe "sets" do
    test "are loaded as a MapSet" do
      for yaml <- [
            "!!set\n? 1\n? a\n",
            "!!set {1, a}",
            "!!set {? 1, ? a}",
            "!!set {1: null, a: ~}"
          ] do
        assert Exyaml.loads(yaml) == MapSet.new([1, "a"])
      end

      assert Exyaml.loads("!!set {}") == MapSet.new()
      assert Exyaml.loads("!!set\n? 1\n? 1\n") == MapSet.new([1])
      assert Exyaml.loads("- &s !!set\n  ? 1\n- *s\n") == [MapSet.new([1]), MapSet.new([1])]
      assert Exyaml.loads("%YAML 1.1\n---\n!!set {1}") == MapSet.new([1])
    end

    test "are loaded back unchanged" do
      for set <- [
            MapSet.new(),
            MapSet.new([nil]),
            MapSet.new([1, 1.0, "1", true, nil, "a: b", "x\ny", ~D[2020-07-24]]),
            MapSet.new([[1, [2]], %{"a" => %{"b" => 1}}, [], %{}]),
            MapSet.new([MapSet.new([1]), MapSet.new()]),
            MapSet.new([%{"a" => 1, String.duplicate("k", 1100) => [2]}, 3]),
            MapSet.new([%{String.duplicate("k", 1100) => [2], "z" => 1}, 3])
          ],
          data <- [set, [set, 1], %{"k" => set}, %{set => 1}, %{[set] => set}, [[[set]]]] do
        assert round_trip(data) == data
      end
    end

    test "with values or with another kind of node raise a ParseError" do
      for {yaml, message} <- [
            {"!!set\na: 1\nb: 2\n", "Invalid set, the key has a value: line 2, col 4"},
            {"!!set {a, b: []}", "Invalid set, the key has a value: line 1, col 14"},
            # the value must not be lost if the key is repeated
            {"!!set {a: 1, a}", "Invalid set, the key has a value: line 1, col 11"},
            {"!!set\na: 1\na:\n", "Invalid set, the key has a value: line 2, col 4"},
            {"!!set [a]", "Invalid set: line 1, col 7"},
            {"!!set []", "Invalid set: line 1, col 7"},
            {"a: !!set b", "Invalid set: line 1, col 10"},
            {"!!set", "Invalid set: line 1, col 1"}
          ] do
        assert_raise Exyaml.ParseError, message, fn -> Exyaml.loads(yaml) end
      end
    end
  end

  describe "ordered maps" do
    test "are loaded as a list of tuples with the keys as strings" do
      for yaml <- ["!!omap\n- b: 1\n- a: 2\n- b: 3\n", "!!omap [b: 1, {a: 2}, b: 3]"] do
        assert Exyaml.loads(yaml) == [{"b", 1}, {"a", 2}, {"b", 3}]
      end

      assert Exyaml.loads("!!omap []") == []
      assert Exyaml.loads("!!omap [1: x, [2]: ]") == [{1, "x"}, {[2], nil}]
      assert Exyaml.loads("- &e\n  a: 1\n- !!omap\n  - *e\n") == [%{"a" => 1}, [{"a", 1}]]
      assert round_trip(a: 1, b: [c: %{d: 2}]) == [{"a", 1}, {"b", [{"c", %{"d" => 2}}]}]
    end

    test "with keys of other types than atoms are loaded back unchanged" do
      assert Exyaml.dumps([{"b", 1}, {"a", "x"}]) == "!!omap\n- b: 1\n- a: x\n"
      assert Exyaml.dumps(%{[{"a", 1}] => 2}) == ~s(!!omap [{"a": 1}]: 2\n)

      for list <- [
            [{"a", nil}],
            [{"b", 1}, {"a", 2}, {"b", 3}],
            [{"a", 1}, {nil, 2}, {true, 3}],
            [{~D[2020-07-24], "x"}, {1, 2}, {[1], %{}}, {%{"a" => 1}, []}, {MapSet.new([1]), 1}],
            [{"", ""}, {"a: b", "x\ny"}, {"x\ny", %{"c" => [1]}}, {<<255>>, [{"d", []}]}],
            [{String.duplicate("k", 1100), %{"a" => 1}}, {"b", MapSet.new([1])}]
          ],
          data <- [
            list,
            [list, 1],
            %{"k" => list},
            %{list => 1},
            MapSet.new([list]),
            [{"o", list}]
          ] do
        assert round_trip(data) == data
      end
    end

    test "are only written for lists of pairs" do
      assert Exyaml.dumps([{"a", 1}, {:b, 2}, {3, 4}]) == "!!omap\n- a: 1\n- b: 2\n- 3: 4\n"

      for list <- [[{"a", 1}, 2], [2, {"a", 1}], [{1, 2, 3}], [{1}]] do
        assert_raise FunctionClauseError, fn -> Exyaml.dumps(list) end
      end
    end

    test "with invalid entries raise a ParseError" do
      entry = "Invalid ordered map, an entry must be a mapping with one key"

      for {yaml, message} <- [
            {"!!omap\n- a: 1\n- b: 2\n  c: 3\n", entry <> ": line 3, col 3"},
            {"!!omap\n- a: 1\n  a: 2\n", entry <> ": line 2, col 3"},
            {"!!omap [{a: 1, a: 1}]", entry <> ": line 1, col 9"},
            {"!!omap [a: 1, b]", entry <> ": line 1, col 15"},
            {"!!omap\n- a: 1\n- {}\n", entry <> ": line 3, col 3"},
            {"!!omap [!!set {a}]", entry <> ": line 1, col 15"},
            {"!!omap {a: 1}", "Invalid ordered map: line 1, col 8"},
            {"a: !!omap b", "Invalid ordered map: line 1, col 11"},
            {"!!omap", "Invalid ordered map: line 1, col 1"}
          ] do
        assert_raise Exyaml.ParseError, message, fn -> Exyaml.loads(yaml) end
      end
    end
  end

  test "a key without a value can be followed by a line with less indentation" do
    # yamerl fails for such input if the line has a key
    one = %{1 => nil}

    for {yaml, loaded} <- [
          {"a:\n  ? 1\nb: 2\n", %{"a" => one, "b" => 2}},
          {"a:\n  ? 1\n\n# c\n'b':\n  c: 2\n", %{"a" => one, "b" => %{"c" => 2}}},
          {"a:\n  b:\n    ? 1\nc: 2\n", %{"a" => %{"b" => one}, "c" => 2}},
          {"a:\n  - ? 1\nb: 2\n", %{"a" => [one], "b" => 2}},
          {"a:\n  ? - ? 1\nb: 2\n", %{"a" => %{[one] => nil}, "b" => 2}},
          {"a:\n  ? |+\n    x\n\nb: 2\n", %{"a" => %{"x\n\n" => nil}, "b" => 2}},
          {"a:\n  !!set\n  ? 1\nb: 2\n", %{"a" => MapSet.new([1]), "b" => 2}}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end

    # the positions of later errors are not changed
    for prefix <- ["a:\n  ? 1\n  :\n", "a:\n  ? 1\n  ? 2\n"] do
      message = ~r/: line 5, col 4$/
      assert_raise Exyaml.ParseError, message, fn -> Exyaml.loads(prefix <> "b: 2\nc: ]\n") end
    end
  end

  describe "a tag on the line after a value with a tag" do
    test "belongs to the next key" do
      for {yaml, loaded} <- [
            {"a: !!str\n!!str b: 1\n", %{"a" => "", "b" => 1}},
            {"a: !!str\n!!str : 1\n", %{"a" => "", "" => 1}},
            {"a: !!str\n!!str 'b': 1", %{"a" => "", "b" => 1}},
            {"a: !!null\n!!str 1: 1\n", %{"a" => nil, "1" => 1}},
            {"a: !\n! b: 1\n", %{"a" => "", "b" => 1}},
            {"a: !!str\r\n!!str b: 1\r\n", %{"a" => "", "b" => 1}},
            {"a: !!str # c\n\n# d\n!!str b: 1\n", %{"a" => "", "b" => 1}},
            {"a: !!str\n!!str b: !!str\n!!str c: !!str\n", %{"a" => "", "b" => "", "c" => ""}},
            {"a:\n  b: !!str\n  !!str c: 1\n", %{"a" => %{"b" => "", "c" => 1}}},
            {"- a: !!str\n  !!str b: 1\n", [%{"a" => "", "b" => 1}]},
            {"a: !!str\n  b\n!!str c: 1\n", %{"a" => "b", "c" => 1}},
            {"a:\n  !!str\n  b\n!!str c: 1\n", %{"a" => "b", "c" => 1}},
            {"- a:\n    !!str\n    b\n  !!str c: 1\n", [%{"a" => "b", "c" => 1}]},
            {"a: !!str\n!!seq [b]: 1\n", %{"a" => "", ["b"] => 1}}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end

    test "belongs to the next key if there are anchors, too" do
      for {yaml, loaded} <- [
            {"a: !!str &x\n!!str b: *x\n", %{"a" => "", "b" => ""}},
            {"a: &x !!str\n!!str b: *x\n", %{"a" => "", "b" => ""}},
            {"a: !!str\n&y !!str b: *y\n", %{"a" => "", "b" => "b"}},
            {"a: !!str\n!!str &y b: *y\n", %{"a" => "", "b" => "b"}},
            {"a: &x !!str\n&y !!str b: [*x, *y]\n", %{"a" => "", "b" => ["", "b"]}},
            {"a: !!str\n&y !!str : [*y, 1]\n", %{"a" => "", "" => ["", 1]}},
            {"a:\n  !!str\n&y !!str b: *y\n", %{"a" => "", "b" => "b"}},
            {"a:\n  !!str &x\n&y !!str b: [*x, *y]\n", %{"a" => "", "b" => ["", "b"]}}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end

    test "belongs to the next key if the key is an anchored collection" do
      for {yaml, loaded} <- [
            {"a: !!str\n&y !!seq [b]: *y\n", %{"a" => "", ["b"] => ["b"]}},
            {"a: !!str\n&y !!seq []: *y\n", %{"a" => "", [] => []}},
            {"a: !!str\n&y !!seq [&z b]: [*y, *z]\n", %{"a" => "", ["b"] => [["b"], "b"]}},
            {"a: !!str &x\n&y !!map {b: *x}: *y\n", %{"a" => "", %{"b" => ""} => %{"b" => ""}}},
            {"a:\n  !!str\n&y\t!!seq [b]: *y\n", %{"a" => "", ["b"] => ["b"]}},
            {"- !!map\n  &y !!map {b: 1}: *y\n", [%{%{"b" => 1} => %{"b" => 1}}]}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end

    test "belongs to the first key of a nested mapping" do
      for {yaml, loaded} <- [
            {"a: !!map\n  !!str b: 1\n", %{"a" => %{"b" => 1}}},
            {"a: !!map &x\n  !!str b: 1\nc: *x\n", %{"a" => %{"b" => 1}, "c" => %{"b" => 1}}},
            {"- !!map\n  !!str b: 1\n- 2\n", [%{"b" => 1}, 2]},
            {"- !!map\n  &y !!str b: *y\n", [%{"b" => "b"}]},
            {"- !!map &x\n  &y !!str b: 1\n- *x\n", [%{"b" => 1}, %{"b" => 1}]},
            {"!!map\n&y !!str b: *y\n", %{"b" => "b"}},
            {"? !!map\n  &y !!str b: 1\n: 2\n", %{%{"b" => 1} => 2}}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end

    test "is an error if it belongs to the same value" do
      for {yaml, message} <- [
            {"a: !!str\n  !!str b\n", ~r/^Multiple tag properties.*: line 2, col 3$/},
            {"a: !!str\n  &y !!str b\n", ~r/^Multiple tag properties.*: line 2, col 6$/},
            {"a: !!str !!str b\n", ~r/^Multiple tag properties.*: line 1, col 10$/},
            {"a: !!str\nb\n!!str c: 1\n", ~r/^Multiple tag properties.*: line 3, col 1$/},
            {"a: !!null\n  !!str b: 1\n", ~r/^Multiple tag properties.*: line 2, col 3$/},
            {"a: !!str\n!!str\n", ~r/key not found: line 2, col 1$/},
            {"a: !!str\n!!str b\n", ~r/key not found: line 2, col 1$/}
          ] do
        assert_raise Exyaml.ParseError, message, fn -> Exyaml.loads(yaml) end
      end
    end

    test "is not changed if the line is a part of the value" do
      for {yaml, loaded} <- [
            {"!!str v\n&y !!null - b\n", "v &y !!null - b"},
            {"- !!str v\n  !!str : 1\n", [%{"v !!str" => 1}]}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end

    test "does not hide other errors" do
      for {yaml, message} <- [
            {"a: !!int\n!!str b: 1\n", ~r/^Invalid integer: line 1, col 4$/},
            {"a: !!str |\n   v\n  &y !!str b\n",
             ~r/^Invalid block scalar indentation: line 1, col 10$/},
            {"a: !!str\n!!str b: ]\n", ~r/closing character.*: line 2, col 10$/},
            {"a: !!str\n&y !!str b: ]\n", ~r/closing character.*: line 2, col 13$/},
            {"a: !!str\n&y !!str b: 1\nc: ]\n", ~r/closing character.*: line 3, col 4$/}
          ] do
        assert_raise Exyaml.ParseError, message, fn -> Exyaml.loads(yaml) end
      end
    end
  end

  describe "a value that contains an empty value" do
    test "can be followed by a key of an outer mapping" do
      for {yaml, loaded} <- [
            {"k:\n  - {a}\nl: 1\n", %{"k" => [%{"a" => nil}], "l" => 1}},
            {"k:\n  - {a} # c\nl: 1\n", %{"k" => [%{"a" => nil}], "l" => 1}},
            {"k:\n  - [a: ]\nl: 1\n", %{"k" => [[%{"a" => nil}]], "l" => 1}},
            {"k:\n  - [a: {b}]\nl: 1\n", %{"k" => [[%{"a" => %{"b" => nil}}]], "l" => 1}},
            {"k:\n  - {a, b: 1}\nl: 1\n", %{"k" => [%{"a" => nil, "b" => 1}], "l" => 1}},
            {"k:\n- !!set {a, b}\nl: 1\n", %{"k" => [MapSet.new(["a", "b"])], "l" => 1}},
            {"k:\n  - {a,\n     b}\nl: 1\n", %{"k" => [%{"a" => nil, "b" => nil}], "l" => 1}},
            {"k:\n  - {&x : 1}\nl: *x\n", %{"k" => [%{nil => 1}], "l" => nil}},
            {"k:\n  a:\n    &x\nl: *x\n", %{"k" => %{"a" => nil}, "l" => nil}},
            {"k:\n  a:\n    !!str\nl: 1\n", %{"k" => %{"a" => ""}, "l" => 1}},
            {"k:\n  ? a\n  : &x\nl: *x\n", %{"k" => %{"a" => nil}, "l" => nil}}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end
  end

  describe "a list whose last item has only a tag or an anchor" do
    test "can be followed by a key of an outer mapping" do
      for {yaml, loaded} <- [
            {"k:\n  - !!str\nl: 1\n", %{"k" => [""], "l" => 1}},
            {"k:\n  - !!null\nl: 1\n", %{"k" => [nil], "l" => 1}},
            {"k:\n  - !\nl: 1\n", %{"k" => [""], "l" => 1}},
            {"k:\n  - &x\nl: *x\n", %{"k" => [nil], "l" => nil}},
            {"k:\n  - !!str &x\nl: *x\n", %{"k" => [""], "l" => ""}},
            {"k:\n  - &x !!str\nl: *x", %{"k" => [""], "l" => ""}},
            {"k:\n- !!str\nl: 1\n", %{"k" => [""], "l" => 1}},
            {"k:\n- a\n- &x\nl: *x\n", %{"k" => ["a", nil], "l" => nil}},
            {"k:\r\n  - &x\r\nl: *x\r\n", %{"k" => [nil], "l" => nil}},
            {"k:\n  - &x # c\n\n# c\nl: *x\n", %{"k" => [nil], "l" => nil}},
            {"k:\n  -\n    &x\nl: *x\n", %{"k" => [nil], "l" => nil}},
            {"k:\n  - - &x\nl: *x\n", %{"k" => [[nil]], "l" => nil}},
            {"k:\n  - a:\n    - &x\nl: *x\n", %{"k" => [%{"a" => [nil]}], "l" => nil}},
            {"- k:\n    - &x\n  l: *x\n", [%{"k" => [nil], "l" => nil}]},
            {"- k:\n  - &x\n  l: *x\n", [%{"k" => [nil], "l" => nil}]},
            {"? k\n:\n  - &x\nl: *x\n", %{"k" => [nil], "l" => nil}},
            {"k:\n  - &x\nl:\n  - &y\nm: [*x, *y]\n",
             %{"k" => [nil], "l" => [nil], "m" => [nil, nil]}}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end

    test "can be followed by all kinds of keys" do
      for {key, loaded} <- [
            {"&y l", "l"},
            {"!!str 1", "1"},
            {"'l'", "l"},
            {"[l]", ["l"]},
            {"&y [&z l]", ["l"]},
            {"{l: 1}", %{"l" => 1}},
            {"*x ", nil},
            {"? l\n", "l"}
          ] do
        yaml = "k:\n  - &x\n#{key}: 1\n"
        assert {yaml, Exyaml.loads(yaml)} == {yaml, %{"k" => [nil], loaded => 1}}
      end
    end

    test "does not change values that continue on the next line" do
      for {yaml, loaded} <- [
            {"k:\n  - &x\n    a: 1\nl: *x\n", %{"k" => [%{"a" => 1}], "l" => %{"a" => 1}}},
            {"k:\n  - &x\n    a\nl: *x\n", %{"k" => ["a"], "l" => "a"}},
            {"k:\n  - !!str 'a\n   b: c'\nl: 1\n", %{"k" => ["a b: c"], "l" => 1}},
            {"k:\n  - !!str |\n    a: 1\nl: 1\n", %{"k" => ["a: 1\n"], "l" => 1}}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end

    test "does not hide errors or change their positions" do
      for {yaml, message} <- [
            {"k:\n  - &x\nl: ]\n", ~r/closing character.*: line 3, col 4$/},
            {"k:\n  - &x\nl: 1\nm: ]\n", ~r/closing character.*: line 4, col 4$/},
            {"k:\n  - &x\nl\n", ~r/^Expected .*: line 3, col 1$/},
            {"k:\n  - !!int\nl: 1\n", ~r/^Invalid integer: line 2, col 5$/},
            {"[a]*x\na: &x\n", ~r/^Invalid character found: line 1$/},
            {"? &x\n[a]\nb: 1\n", ~r/^Invalid character found: line 2$/}
          ] do
        assert_raise Exyaml.ParseError, message, fn -> Exyaml.loads(yaml) end
      end
    end
  end

  describe "a key without a value that is followed by an ordinary key" do
    test "is loaded with the value nil" do
      for {yaml, loaded} <- [
            {"? 1\nb: 2\n", %{1 => nil, "b" => 2}},
            {"? 1\nb: 2", %{1 => nil, "b" => 2}},
            {"? a\n\n# c\nb: 1\n", %{"a" => nil, "b" => 1}},
            {"? a\r\nb: 1\r\n", %{"a" => nil, "b" => 1}},
            {"? a\nb:\n  - 1\n? c\nd: 2\n", %{"a" => nil, "b" => [1], "c" => nil, "d" => 2}},
            {"!!set\n? a\nb:\n", MapSet.new(["a", "b"])},
            {"k:\n  ? a\n  b: 1\nl: 2\n", %{"k" => %{"a" => nil, "b" => 1}, "l" => 2}},
            {"- ? a\n  b: 1\n- c\n", [%{"a" => nil, "b" => 1}, "c"]},
            {"x\n---\n? a\nb: 1\n", ["x", %{"a" => nil, "b" => 1}]}
          ] do
        assert {yaml, load_one_or_all(yaml)} == {yaml, loaded}
      end
    end

    test "can be of any type" do
      for {key, loaded} <- [
            {"'a'", "a"},
            {"|\n  a", "a\n"},
            {"[a]", ["a"]},
            {"[a: 1]", [%{"a" => 1}]},
            {"[[a: 1]]", [[%{"a" => 1}]]},
            {"[a,\n  b]", ["a", "b"]},
            {"{a: 1}", %{"a" => 1}},
            {"a: 1", %{"a" => 1}},
            {"- a", ["a"]},
            {"- a\n  -", ["a", nil]},
            {"- &x", [nil]},
            {"- ? a", [%{"a" => nil}]},
            {"!!str", ""}
          ] do
        yaml = "? #{key}\nb: 2\n"
        assert {yaml, Exyaml.loads(yaml)} == {yaml, %{loaded => nil, "b" => 2}}
      end
    end

    test "can be followed by all kinds of keys" do
      for {key, loaded} <- [
            {"'b'", "b"},
            {"[b]", ["b"]},
            {"{b: 1}", %{"b" => 1}},
            {"&x b", "b"},
            {"&x [b]", ["b"]},
            {"!!str 1", "1"},
            {"?b", "?b"},
            {"-b", "-b"}
          ],
          {first, first_loaded} <- [{"a", "a"}, {"", nil}] do
        yaml = "? #{first}\n#{key}: 2\n"
        assert {yaml, Exyaml.loads(yaml)} == {yaml, %{first_loaded => nil, loaded => 2}}
      end
    end

    test "is kept if the key is empty" do
      for {yaml, loaded} <- [
            {"?\na: 1\n", %{nil => nil, "a" => 1}},
            {"?\na: 1", %{nil => nil, "a" => 1}},
            {"? # c\n\na: 1\n", %{nil => nil, "a" => 1}},
            {"? &x\na: 1\n", %{nil => nil, "a" => 1}},
            {"x: 1\n?\na: 1\n", %{nil => nil, "a" => 1, "x" => 1}},
            {"k:\n  ?\n  a: 1\n", %{"k" => %{nil => nil, "a" => 1}}},
            {"!!set\n?\na:\n", MapSet.new([nil, "a"])}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end

    test "keeps its tag and anchor if the key is empty" do
      for {yaml, loaded} <- [
            {"? &x\nb: 1\nc: *x\n", %{nil => nil, "b" => 1, "c" => nil}},
            {"? &x\n&y b: 1\nc: *x\nd: *y\n", %{nil => nil, "b" => 1, "c" => nil, "d" => "b"}},
            {"? &x # c\n\n&y b: 1\n", %{nil => nil, "b" => 1}},
            {"? !!str\n!!str b: 1\n", %{"" => nil, "b" => 1}},
            {"? !!str\n[b]: 1\n", %{"" => nil, ["b"] => 1}},
            {"? !!str &x\n&y b: 1\n", %{"" => nil, "b" => 1}},
            {"? !!str\n&y b: 1\n", %{"" => nil, "b" => 1}},
            {"k:\n  ? &x\n  &y b: 1\n", %{"k" => %{nil => nil, "b" => 1}}},
            {"k:\n  ? &x\n&y b: *x\n", %{"k" => %{nil => nil}, "b" => nil}}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end

      for {tag, key} <- [{"seq", "[b]"}, {"set", "{b}"}, {"map", "{b: 1}"}, {"omap", "[b: 1]"}] do
        yaml = "? !!#{tag}\n#{key}: 1\n"

        assert_raise Exyaml.ParseError, ~r/^Invalid .*: line 1, col 3$/, fn ->
          flunk(inspect({yaml, Exyaml.loads(yaml)}))
        end
      end
    end

    test "can be followed by a line with anchors inside a flow collection" do
      for {yaml, loaded} <- [
            {"?\nb: &x [&y 1]\nc: *x\n", %{nil => nil, "b" => [1], "c" => [1]}},
            {"?\nb: [&x [], *x]\n", %{nil => nil, "b" => [[], []]}},
            {"?\nb: &x {&y c: 1}\nd: *y\n", %{nil => nil, "b" => %{"c" => 1}, "d" => "c"}},
            {"? &k\n&x [&y c]: 1\nd: *x\ne: *k\n",
             %{nil => nil, ["c"] => 1, "d" => ["c"], "e" => nil}},
            {"? a\nb: &x [&y 1]\nc: *y\n", %{"a" => nil, "b" => [1], "c" => 1}},
            {"k:\n  ?\nb: &x [&y 1]\n", %{"k" => %{nil => nil}, "b" => [1]}}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end

    test "is not looked for inside a flow collection" do
      # 字下げのない行が続いても、字下げがある場合と同じくらいの処理量で読める
      [flat, indented] =
        for indent <- ["", "  "] do
          yaml = "? [a,\n" <> String.duplicate(indent <> "[b], c,\n", 1_000) <> indent <> "d]\n"
          {:reductions, before} = Process.info(self(), :reductions)
          assert [{[_ | _], nil}] = yaml |> Exyaml.loads() |> Map.to_list()
          {:reductions, later} = Process.info(self(), :reductions)
          later - before
        end

      assert flat < indented * 1.5
    end

    test "does not change a tagged key that continues on the next line" do
      for {yaml, loaded} <- [
            {"? !!str 'a\nb: c'\n: 1\n", %{"a b: c" => 1}},
            {"? &x \"a\nb: c\"\n: *x\n", %{"a b: c" => "a b: c"}},
            {"? &x [a, &y\nb]\n: 1\n", %{["a", "b"] => 1}},
            {"? [!!str\nb: c]\n: 1\n", %{[%{"b" => "c"}] => 1}},
            {"? !!set\n  {b}\n: 1\n", %{MapSet.new(["b"]) => 1}},
            {"? !!seq\n- b\n: 1\n", %{["b"] => 1}},
            {"? !!seq\n[b]\n: 1\n", %{["b"] => 1}},
            {"? &x\n|\n  t\n: 1\n", %{"t\n" => 1}},
            {"k:\n  ? &x\n\n# c\n    b\n  : 1\n", %{"k" => %{"b" => 1}}},
            {"? !!str\n: 1\nb: 2\n", %{"" => 1, "b" => 2}}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end

    test "does not change what is read correctly" do
      for {yaml, loaded} <- [
            {"?\n: 1\na: 2\n", %{nil => 1, "a" => 2}},
            {"?\n- a\nb: 1\n", %{["a"] => nil, "b" => 1}},
            {"? a\n: b\nc: 1\n", %{"a" => "b", "c" => 1}},
            {"? a\n: \nc: 1\n", %{"a" => nil, "c" => 1}},
            {"? a\n:\nc: 1\n", %{"a" => nil, "c" => 1}},
            {"k:\n  ? a\n  :\nc: 1\n", %{"k" => %{"a" => nil}, "c" => 1}},
            {"? 'a\nb': 1\n", %{%{"a b" => 1} => nil}},
            {"? \"a\nb: c\"\n", %{"a b: c" => nil}},
            {"? a\n  b\n: 1\n", %{"a b" => 1}},
            {"? |\n  a\n  b: 1\n", %{"a\nb: 1\n" => nil}}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end

    test "does not change the errors after it" do
      for {yaml, message} <- [
            {"? a\nb: 1\nc: ]\n", ~r/closing character.*: line 3, col 4$/},
            {"?\nb: 1\nc: ]\n", ~r/closing character.*: line 3, col 4$/},
            {"? a\nb: ]\n", ~r/closing character.*: line 2, col 4$/},
            {"? a\nb\n", ~r/^Expected .*: line 2, col 1$/},
            {"?\nb\nb: 1\n", ~r/line \d/},
            {"? a\nb: \f\n", ~r/^Invalid character found: line \d$/}
          ] do
        assert_raise Exyaml.ParseError, message, fn -> Exyaml.loads(yaml) end
      end
    end

    defp load_one_or_all(yaml) do
      case Exyaml.loads_all(yaml) |> Enum.to_list() do
        [document] -> document
        documents -> documents
      end
    end
  end

  describe "a block mapping that starts with an empty key directly after ?" do
    test "raises a ParseError" do
      for {yaml, line, col} <- [
            {"? : 1\n: 2\n", 1, 3},
            {"? : 1\n", 1, 3},
            {"? :\n", 1, 3},
            {"? :", 1, 3},
            {"? : ", 1, 3},
            {"? : # c", 1, 3},
            {"- ? :", 1, 5},
            {"? :\n: 2\n", 1, 3},
            {"? :\na: 2\n", 1, 3},
            {"? : !!str\n", 1, 3},
            {"?   : 1\n: 2\n", 1, 5},
            {"? :\n    1\n: 2\n", 1, 3},
            {"? : 1\n  a: 2\n: 3\n", 1, 3},
            {"? : [a]\n", 1, 3},
            {"? : &x 1\n", 1, 3},
            {"? : &x [1]\n", 1, 3},
            {"a: &x 1\n? : *x\n", 2, 3},
            {"- ? : 1\n  : 2\n", 1, 5},
            {"k:\n  ? : 1\n  : 2\n", 2, 5},
            {"a: 1\n? : 1\n: 2\n", 2, 3},
            {"? a\n? : 1\n", 2, 3},
            {"[a, {b: 1}]: 1\n? : 1\n", 2, 3},
            {"!!set\n? :\n", 2, 3},
            {"a\n---\n? : 1\n", 3, 3}
          ] do
        message = ~s(Unsupported ":" directly after "? ": line #{line}, col #{col})

        assert_raise Exyaml.ParseError, message, fn ->
          flunk(inspect({yaml, Exyaml.loads_all(yaml) |> Enum.to_list()}))
        end
      end
    end

    test "does not affect similar forms" do
      for {yaml, loaded} <- [
            {"? {: 1}\n: 2\n", %{%{nil => 1} => 2}},
            {"? null: 1\n: 2\n", %{%{nil => 1} => 2}},
            {"?\t: 1\n", %{%{nil => 1} => nil}},
            {"? \"\" : 1\n: 2\n", %{%{"" => 1} => 2}},
            {"? &x : 1\n: 2\n", %{%{nil => 1} => 2}},
            {"? !!str : 1\n: 2\n", %{%{"" => 1} => 2}},
            {"a: 1\n: 2\n", %{"a" => 1, nil => 2}},
            {"a: 1\n&x : 2\n", %{"a" => 1, nil => 2}},
            {"a: 1\n!!str : 2\n", %{"a" => 1, "" => 2}},
            {"a: 1\n! : 2\n", %{"a" => 1, "" => 2}},
            {"! : 1\n", %{"" => 1}},
            {"- ! : 1\n", [%{"" => 1}]},
            {"? ! : 1\n: 2\n", %{%{"" => 1} => 2}},
            {"? ! &x : 1\n: 2\n", %{%{"" => 1} => 2}},
            {"? !\n: 1\n", %{"" => 1}},
            {"a: &x 1\n*x : 2\n", %{"a" => 1, 1 => 2}},
            {"? ", %{nil => nil}},
            {"?   ", %{nil => nil}},
            {"? # :", %{nil => nil}},
            {"- a: 1\n  ? ", [%{"a" => 1, nil => nil}]},
            {"?\n: 1\n", %{nil => 1}},
            {"? # : 1\n: 1\n", %{nil => 1}},
            {"? &x\n: 1\n", %{nil => 1}},
            {"?\na: 1\n", %{nil => nil, "a" => 1}},
            {"? :a\n: 2\n", %{":a" => 2}},
            {"? 'a\n  ? : 1'\n", %{"a ? : 1" => nil}},
            {"? |\n  ? : 1\n", %{"? : 1\n" => nil}},
            {"[? : 1, b]\n", [%{nil => 1}, "b"]},
            {"{? : 1, a: 2}\n", %{nil => 1, "a" => 2}},
            {"? [[a], ? : 1]\n: 2\n", %{[["a"], %{nil => 1}] => 2}}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end
  end

  describe "a block mapping that starts with ? directly after ?" do
    @nested ~s(Unsupported or wrongly indented "? " after another "? ")

    test "raises a ParseError" do
      for {yaml, position} <- [
            {"? ? a\n  : 1\n", "line 1, col 3"},
            {"? ? 1\n", "line 1, col 3"},
            {"? ? 1", "line 1, col 3"},
            {"? ? 1\nb: 2\n", "line 1, col 3"},
            {"? ? a\n  : 1\n: 2\n", "line 1, col 3"},
            {"? ?\n", "line 1, col 3"},
            {"? ?", "line 1, col 3"},
            {"? ? ? a\n", "line 1, col 3"},
            {"?\n  ? a\n", "line 2, col 3"},
            {"? # comment\n  ? a\n", "line 2, col 3"},
            {"? &x\n  ? a\n", "line 2, col 3"},
            {"? a\n? ? b\n", "line 2, col 3"},
            {"a: 1\n? ? b\n", "line 2, col 3"},
            {"k:\n  - ? ? a\n", "line 2, col 7"},
            {"x\n---\n? ? a\n", "line 3, col 3"},
            # invalid YAML, the second key is indented too much
            {"? [a]\n  ? b\n", "line 2, col 3"},
            {"? 'x'\n  ? b\n", "line 2, col 3"},
            {"? {a: 1}\n  ? b\n", "line 2, col 3"}
          ] do
        error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads_all(yaml) end
        assert {yaml, Exception.message(error)} == {yaml, "#{@nested}: #{position}"}
      end
    end

    test "is supported in other places" do
      for {yaml, loaded} <- [
            {"? {? a : 1}\n", %{%{"a" => 1} => nil}},
            {"? [? a : 1]\n: 2\n", %{[%{"a" => 1}] => 2}},
            {"? - ? a\n", %{[%{"a" => nil}] => nil}},
            {"? a: 1\n: 2\n", %{%{"a" => 1} => 2}},
            {"? a: 1\n  ? b\n: 2\n", %{%{"a" => 1, "b" => nil} => 2}},
            {"? a\n? b\n", %{"a" => nil, "b" => nil}},
            {"?\n? b\n", %{nil => nil, "b" => nil}},
            {"? a\n: ? b\n", %{"a" => %{"b" => nil}}},
            {"? a\n:\n  ? b\n  : 1\n", %{"a" => %{"b" => 1}}},
            {"a:\n  ? b\n", %{"a" => %{"b" => nil}}},
            {"- ? a\n  ? b\n- ? c\n", [%{"a" => nil, "b" => nil}, %{"c" => nil}]},
            {"? |\n  ? a\n", %{"? a\n" => nil}},
            {"? '? a'\n", %{"? a" => nil}}
          ] do
        assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      end
    end
  end

  test "an unfinished set or ordered map raises a ParseError" do
    for yaml <- ["!!set {a:", "!!omap [a:", "!!omap [{a: 1, b: 2}, c:", "!!omap [a, {b:"] do
      # the parser must not run forever
      task = Task.async(fn -> catch_error(Exyaml.loads(yaml)) end)

      assert {:ok, %Exyaml.ParseError{}} =
               Task.yield(task, 2000) || Task.shutdown(task, :brutal_kill)
    end
  end
end
