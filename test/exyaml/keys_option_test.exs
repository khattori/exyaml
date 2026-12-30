defmodule Exyaml.KeysOptionTest do
  use ExUnit.Case

  defp atoms(yaml), do: Exyaml.loads(yaml, keys: :existing_atoms)

  # a name that no code turns into an atom
  defp unknown(), do: "unknown_#{System.unique_integer([:positive])}_key"

  test "keys are strings by default" do
    yaml = "a: 1\nb: !!omap [a: 2]\n"
    loaded = %{"a" => 1, "b" => [{"a", 2}]}

    assert Exyaml.loads(yaml) == loaded
    assert Exyaml.loads(yaml, []) == loaded
    assert Exyaml.loads(yaml, keys: :strings) == loaded
  end

  test "maps and keyword lists with atom keys are loaded back" do
    for data <- [
          %{a: 1, b: %{c: [%{d: nil}]}},
          [b: 1, a: 2, b: 3],
          [a: %{b: [c: 1]}],
          %{%{a: 1} => %{b: 2}, [a: 1] => 2},
          MapSet.new([%{a: 1}]),
          %{:"a b" => 1, :"" => 2, :é => 3, :"x\ny" => 4, :"a\0" => 5},
          %{:a => 1, 2 => 3, nil => 4, true => 5, ~D[2020-07-24] => 6, [1] => 7},
          [a: 1, nil: 2, true: 3]
        ] do
      assert data |> Exyaml.dumps() |> atoms() == data
    end
  end

  test "values and elements stay strings" do
    assert atoms("a: b\nb: [a, b]\n") == %{a: "b", b: ["a", "b"]}
    assert atoms("a") == "a"
    assert atoms("!!set {a, b}") == MapSet.new(["a", "b"])
    assert atoms("[a, b]: 1") == %{["a", "b"] => 1}
  end

  test "all keys of a map stay strings if one of them is not an existing atom" do
    key = unknown()

    assert atoms("a: 1\n#{key}: {b: 2}\n") == %{"a" => 1, key => %{b: 2}}
    assert atoms("a: {b: 1, #{key}: 2}\n") == %{a: %{"b" => 1, key => 2}}
    assert atoms("!!omap [a: 1, #{key}: {b: 2}]") == [{"a", 1}, {key, %{b: 2}}]
    assert atoms("a: 1\n1: 2\n#{key}: 3\n") == %{"a" => 1, 1 => 2, key => 3}

    # no atom has been created
    assert_raise ArgumentError, fn -> String.to_existing_atom(key) end

    # too long for an atom, and not valid UTF-8
    long = String.duplicate("a", 300)
    assert atoms("a: 1\n#{long}: 2\n") == %{"a" => 1, long => 2}
    assert atoms("a: 1\n!!binary /w==: 2\n") == %{"a" => 1, <<255>> => 2}
  end

  test "a map with the key __struct__ is not a struct" do
    for value <- ["true", "null", ".nan", "x"] do
      map = atoms("{__struct__: #{value}, a: 1}")
      refute is_struct(map)
      assert map["a"] == 1
    end
  end

  test "keys are not mixed up with other values" do
    # the atoms have another meaning, such as the values true and .nan
    for word <- ["true", "false", "nil", "nan", "+inf", "-inf", "__struct__"] do
      assert atoms("a: 1\n'#{word}': 2\n") == %{"a" => 1, word => 2}
      assert atoms("!!omap [a: 1, '#{word}': 2]") == [{"a", 1}, {word, 2}]
    end

    # no value gets lost
    for yaml <- [
          ".nan: 1\nnan: 2\n",
          "? {.nan: 1}\n: a\n? {nan: 1}\n: b\n",
          "!!set\n? {.nan: 1}\n? {nan: 1}\n",
          "!!omap [.inf: 1, +inf: 2]"
        ] do
      assert atoms(yaml) == Exyaml.loads(yaml)
    end

    assert atoms("a: 1\n'a': 2\n") == %{a: 2}
  end

  @tag :tmp_dir
  test "all functions support the option", %{tmp_dir: dir} do
    path = Path.join(dir, "test.yml")
    File.write!(path, "a: 1\n")
    opts = [keys: :existing_atoms]

    assert Exyaml.load(path, opts) == %{a: 1}
    assert path |> Exyaml.load_all(opts) |> Enum.to_list() == [%{a: 1}]
    assert "a: 1\n---\nb: 2\n" |> Exyaml.loads_all(opts) |> Enum.to_list() == [%{a: 1}, %{b: 2}]

    for load <- [&Exyaml.load/2, &Exyaml.load_all/2] do
      {:ok, result} = File.open(path, [:read, :utf8], &(&1 |> load.(opts) |> List.wrap()))
      assert result == [%{a: 1}]
    end

    ExUnit.CaptureIO.capture_io("a: 1\n", fn ->
      assert Exyaml.load(:stdio, opts) == %{a: 1}
    end)

    ExUnit.CaptureIO.capture_io("a: 1\n", fn ->
      assert :stdio |> Exyaml.load_all(opts) |> Enum.to_list() == [%{a: 1}]
    end)
  end

  test "invalid options raise an ArgumentError" do
    # they are reported before the input is opened
    for load <- [&Exyaml.loads/2, &Exyaml.loads_all/2, &Exyaml.load/2, &Exyaml.load_all/2],
        opts <- [[keys: :atoms], [keys: nil], [key: :strings], [:keys]] do
      assert_raise ArgumentError, fn -> load.("/missing/file", opts) end
    end
  end
end
