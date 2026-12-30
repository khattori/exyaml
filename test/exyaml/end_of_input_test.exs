defmodule Exyaml.EndOfInputTest do
  use ExUnit.Case

  test "? at the end of the input is a key even without a line break" do
    for {yaml, loaded} <- [
          {"?", %{nil => nil}},
          {"- ?", [%{nil => nil}]},
          {"- a\n- ?", ["a", %{nil => nil}]},
          {"a:\n  ?", %{"a" => %{nil => nil}}},
          {"? a\n?", %{"a" => nil, nil => nil}},
          {"? a\n: b\n?", %{"a" => "b", nil => nil}},
          {"!!set\n? a\n?", MapSet.new(["a", nil])}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
      assert {yaml, Exyaml.loads(yaml <> "\n")} == {yaml, loaded}
    end

    assert "a\n---\n?" |> Exyaml.loads_all() |> Enum.to_list() == ["a", %{nil => nil}]

    for yaml <- ["a: ?", "a: 1\nb: ?"] do
      assert_raise Exyaml.ParseError,
                   ~r/^Block mapping key not allowed here: line \d, col 4$/,
                   fn ->
                     Exyaml.loads(yaml)
                   end
    end
  end

  test "input that is invalid with a line break is invalid without it, too" do
    for start <- ["s:\n&x \n  ", "s:\na\n: ", "- a\n", "[a]\n"], indicator <- ["-", "?"] do
      # "- a\n-" is valid
      if {start, indicator} != {"- a\n", "-"} do
        yaml = start <> indicator
        error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml <> "\n") end
        assert_raise Exyaml.ParseError, Exception.message(error), fn -> Exyaml.loads(yaml) end
      end
    end
  end

  test "? at the end of a text is kept" do
    for {yaml, loaded} <- [
          {"a ?", "a ?"},
          {"a?", "a?"},
          {"??", "??"},
          {"- why ?", ["why ?"]},
          {"a: b\n  ?", %{"a" => "b ?"}},
          {"[?]", ["?"]},
          {"a # ?", "a"},
          {"|\n?", "?"},
          {"|-\n??", "??"},
          {">-\n  \n?", "\n?"},
          {"a: |\n  b\n  ?", %{"a" => "b\n?"}}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "? in an unclosed flow collection raises a ParseError" do
    for yaml <- ["[?", "{?", "{a: ?", "[a, ?", "- [?", "'?", "\"?"] do
      # the parser must not run forever
      task = Task.async(fn -> catch_error(Exyaml.loads(yaml)) end)

      assert {:ok, %Exyaml.ParseError{}} =
               Task.yield(task, 2000) || Task.shutdown(task, :brutal_kill)
    end
  end
end
