defmodule Exyaml.DumperTest do
  use ExUnit.Case
  doctest Exyaml.Dumper

  describe "keyword lists" do
    test "values that take several lines are indented more than the key" do
      for {value, lines} <- [
            {%{b: 1}, ["b: 1"]},
            {%{b: %{c: 1}}, ["b:", "  c: 1"]},
            {MapSet.new([1]), ["!!set", "? 1"]},
            {MapSet.new(), ["!!set", "{}"]},
            {[b: 1], ["!!omap", "- b: 1"]},
            {[b: [c: %{d: 1}]], ["!!omap", "- b:", "    !!omap", "    - c:", "        d: 1"]},
            {[1, 2], ["- 1", "- 2"]},
            {"x\ny", ["|-", "x", "y"]},
            {"x\ny\n", ["|", "x", "y"]}
          ] do
        nested = Enum.map_join(lines, "\n", &("    " <> &1))
        # an empty set is written on one line
        nested = String.replace(nested, "!!set\n    {}", "!!set {}")
        assert Exyaml.dumps(a: value, z: 2) == "!!omap\n- a:\n#{nested}\n- z: 2\n"
      end
    end

    test "the structure of the values is kept" do
      # Exyaml cannot load the tag, but what remains without it is a list of maps
      load = fn data ->
        data |> Exyaml.dumps() |> String.replace("!!omap", "") |> Exyaml.loads()
      end

      long = :binary.copy(<<0, 255>>, 200)

      for value <- [%{"b" => 1, "c" => [1, %{"d" => 2}]}, [1, [2, 3]], "x\n\n  y\n", long, 1, nil] do
        expected = [%{"a" => value}, %{"z" => 2}]
        data = [a: value, z: 2]

        assert load.(data) == expected
        assert load.([data]) == [expected]
        assert load.(%{"k" => data}) == %{"k" => expected}
        assert load.(k: data) == [%{"k" => expected}]
      end
    end

    test "a key that is too long for one line does not break the output" do
      # atoms have up to 255 characters, and this one is dumped as a long binary
      key = String.duplicate("😀", 254) <> <<0>>
      output = Exyaml.dumps([{String.to_atom(key), %{b: 1}}, {:z, 2}])

      assert "!!omap\n- ? !!binary " <> _ = output
      assert output =~ "\n  :\n    b: 1\n- z: 2\n"
      loaded = output |> String.replace("!!omap", "") |> Exyaml.loads()
      assert loaded == [%{key => %{"b" => 1}}, %{"z" => 2}]
    end
  end
end
