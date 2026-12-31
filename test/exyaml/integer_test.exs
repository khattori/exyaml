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

  test "long integers are loaded without a limit" do
    for length <- [100, 101, 102, 5000],
        {prefix, digits, base} <- [
          {"", "1234567890", 10},
          {"", "0000000001", 10},
          {"0x", "123456789abcdefABCDEF0", 16},
          {"0o", "12345670", 8}
        ],
        {sign, factor} <- [{"", 1}, {"+", 1}, {"-", -1}] do
      digits = digits |> String.duplicate(div(length, 8) + 1) |> String.slice(0, length)
      text = sign <> prefix <> digits
      int = factor * String.to_integer(digits, base)

      assert Exyaml.loads(text) === int
      assert Exyaml.loads("- #{text}\n- {#{text}: !!int '#{text}'}") === [int, %{int => int}]
      assert Exyaml.loads("'#{text}'") === text
    end
  end

  test "long text that starts like an integer is loaded as before" do
    digits = String.duplicate("1234567890", 20)

    for text <- [
          digits <> "a",
          digits <> "_1",
          "+-" <> digits,
          "--" <> digits,
          "0x" <> digits <> "g",
          "0o" <> digits,
          "0X" <> digits,
          "-0x" <> digits <> " 1",
          "1.2." <> digits,
          "1e" <> digits
        ] do
      assert Exyaml.loads(text) === text
      assert message("!!int #{text}") == "Invalid integer: line 1, col 7"
    end

    assert Exyaml.loads(digits <> ".5") === String.to_float(digits <> ".5")
    assert Exyaml.loads("-" <> digits <> "e2") === String.to_float("-" <> digits <> ".0e2")
    assert Exyaml.loads("0." <> digits) === String.to_float("0." <> digits)
    assert Exyaml.loads("2020-01-01T00:00:00.#{digits}Z") == ~U[2020-01-01 00:00:00.123456Z]
  end

  test "integers that are too large for Erlang are an error" do
    digits = String.duplicate("1", 1_100_000)

    # 上限は、OTPの版によって違う
    too_large? =
      try do
        is_nil(String.to_integer(digits, 16))
      rescue
        SystemLimitError -> true
      end

    for {before, line, col} <- [{"", 1, 1}, {"- a\n- -", 2, 3}, {"a: !!int ", 1, 10}] do
      yaml = before <> "0x" <> digits <> "\n"

      if too_large?,
        do: assert(message(yaml) == "Integer too large: line #{line}, col #{col}"),
        else: assert(Exyaml.loads(yaml))
    end
  end

  test "a long indentation indicator is an error" do
    digits = String.duplicate("2", 5000)

    for style <- ["|", ">", "|-", "| ", "|+2"],
        {before, line, col} <- [
          {"a: ", 1, 4},
          {"- &x !!str ", 1, 12},
          {"a:\n  ", 2, 3},
          {"[1]: ", 1, 6}
        ],
        rest <- ["", "\n x", " # c\n"] do
      assert message(before <> style <> digits <> rest) ==
               "Invalid block scalar indentation: line #{line}, col #{col}"
    end

    # 100桁までは、今までどおり
    assert Exyaml.loads("a: |#{String.duplicate("9", 100)}\n") == %{"a" => ""}
    assert message("a: |#{String.duplicate("1", 101)}\n") =~ "Invalid block scalar indentation"

    # 先に見つかるエラーがあれば、それを示す
    assert message("a: |x#{digits}\n") =~ "Invalid character in block scalar header: line 1"
    assert message("a: !x!y |#{digits}\n") =~ ~s(Tag handle "!x!" never declared: line 1)

    assert message("a\nb: |#{digits}\n") ==
             ~s(Key without "? " spans several lines: line 1, col 1)

    for text <- ["x |#{digits}", "'|#{digits}'", "\"|#{digits}\"", "|\n  |#{digits}\n"] do
      assert Exyaml.loads("a: " <> text)["a"] =~ "|" <> digits
    end

    assert Exyaml.loads("a: |2 # #{digits}\n   x") == %{"a" => " x"}
  end
end
