defmodule Exyaml.IntegerTest do
  use ExUnit.Case

  @no_digits ~w(+ 0x 0o -0x +0x -0o +0o)

  defp message(yaml),
    do: Exception.message(assert_raise(Exyaml.ParseError, fn -> Exyaml.loads(yaml) end))

  test "text without digits is a string" do
    for text <- @no_digits do
      assert Exyaml.loads(text) == text
      assert Exyaml.loads("a: #{text}\n#{text}: b\n") == %{"a" => text, text => "b"}
      assert Exyaml.loads("- #{text}\n- #{text} # comment\n") == [text, text]
      assert Exyaml.loads("a: &x #{text}\nb: *x\n") == %{"a" => text, "b" => text}
    end

    for text <- ["-" | @no_digits] do
      assert Exyaml.loads("[#{text}, {#{text}: #{text}}]") == [text, %{text => text}]
      assert Exyaml.loads("!!set {#{text}}") == MapSet.new([text])
    end
  end

  test "integers are loaded as before" do
    for {text, int} <- [
          {"0", 0},
          {"-0", 0},
          {"+12", 12},
          {"-12", -12},
          {"007", 7},
          {"0x1F", 31},
          {"-0xa", -10},
          {"0x0", 0},
          {"0o17", 15},
          {"+0o0", 0}
        ] do
      assert Exyaml.loads(text) === int
      assert Exyaml.loads("!!int #{text}") === int
      assert Exyaml.loads("!!int '#{text}'") === int
    end
  end

  test "text without digits is invalid with the tag !!int" do
    for text <- ["''", "'-'" | @no_digits] do
      assert message("a: !!int #{text}\n") =~ "Invalid integer: line 1"
    end

    assert message("a: !!int\n") =~ "Invalid integer: line 1"
    assert message("!!int [1]") =~ "Invalid integer: line 1"
  end

  test "- at the end of the input is an entry of a sequence even without a line break" do
    for yaml <- ["-", "- -", "- a\n-", "-\n-", "a:\n  -", "a:\n-", "a:\n  - b\n  -", "- - -"] do
      assert Exyaml.loads(yaml) == Exyaml.loads(yaml <> "\n")
    end

    assert Exyaml.loads("-") == [nil]
    assert Exyaml.loads("- a\n-") == ["a", nil]
    assert "--- a\n---\n-" |> Exyaml.loads_all() |> Enum.to_list() == ["a", [nil]]

    for yaml <- ["a: -", "a: 1\nb: -"] do
      assert message(yaml) == message(yaml <> "\n")
    end
  end

  test "- at the end of a text is kept" do
    assert Exyaml.loads("a -") == "a -"
    assert Exyaml.loads("- a -") == ["a -"]
    assert Exyaml.loads("a: b\n  -") == %{"a" => "b -"}
    assert Exyaml.loads("--") == "--"

    # no space is added to a block without indentation
    assert Exyaml.loads("|\n-") == "-"
    assert Exyaml.loads("|-\n--") == "--"
    assert Exyaml.loads(">-\n  \n-") == "\n-"

    for style <- ["|", ">", "|-", "|+"], start <- ["", "a: ", "- "], text <- ["-", "a\n  -"] do
      yaml = "#{start}#{style}\n  #{text}"
      assert yaml |> Exyaml.loads() |> inspect() =~ ~r/-"[}\]]?$/
    end
  end
end
