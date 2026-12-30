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
