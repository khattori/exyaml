defmodule Exyaml.ErrorMessageTest do
  use ExUnit.Case, async: true

  defp message(yaml) do
    error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads_all(yaml) end
    Exception.message(error)
  end

  test "values that do not match their tag are shown with their position" do
    for {yaml, message} <- [
          {"a: !!bool x", "Invalid boolean: line 1, col 11"},
          {"a: !!bool maybe\n", "Invalid boolean: line 1, col 11"},
          {"a: !!bool\n  x\nb: 1", "Invalid boolean: line 2, col 3"},
          {"a: !!bool [1]", "Invalid boolean: line 1, col 11"},
          {"a: !!bool\n  b: 1", "Invalid boolean: line 2, col 3"},
          {"a: 1\nb: !!null [1]", "Invalid null: line 2, col 11"},
          {"- !!null {a: 1}\n- b", "Invalid null: line 1, col 10"},
          {~S(!!float "\U00110000"), "Invalid float: line 1, col 9"},
          {~S(!!bool "\U00110000"), "Invalid boolean: line 1, col 8"}
        ] do
      assert {yaml, message(yaml)} == {yaml, message}
    end
  end

  test "empty values that do not match their tag are shown with their position" do
    for {yaml, message} <- [
          {"!!bool", "Invalid boolean: line 1, col 1"},
          {"a: 1\nb: !!bool\nc: 1\n", "Invalid boolean: line 2, col 4"},
          {"- !!bool\n- 1", "Invalid boolean: line 1, col 3"},
          {"? !!bool\ntrue: 1\n", "Invalid boolean: line 1, col 3"},
          {"? !!bool\n:\ntrue: 1\n", "Invalid boolean: line 1, col 3"},
          # アンカーは、行番号を小さくして処理される
          {"a: 1\nb: !!bool &x\nc: 1", "Invalid boolean: line 2, col 4"}
        ] do
      assert {yaml, message(yaml)} == {yaml, message}
    end
  end

  test "valid booleans and nulls are loaded" do
    assert Exyaml.loads("[!!bool true, !!bool FALSE, !!null ~, !!null , !!null x]") ==
             [true, false, nil, nil, nil]
  end

  test "errors in the syntax are shown before the values are built" do
    for {yaml, message} <- [
          {"a: {b", "Unfinished flow collection: line 1, col 6"},
          {"a: {\n  b: 1,\n  c\n", "Unfinished flow collection: line 3, col 4"},
          {"a: {b\n---\nc: 1", "Unfinished flow collection: line 1, col 6"},
          {"}]\ta: true", ~r/^The mapping closing character .*: line 1, col 1$/},
          {"? -\na: !!set x\f", "Invalid character found: line 2, col 11"},
          {"[]*x", "No anchor corresponds to alias \"x\": line 1, col 3"},
          {"{a: 1}*日本", "No anchor corresponds to alias \"日本\": line 1, col 7"}
        ] do
      if is_binary(message),
        do: assert({yaml, message(yaml)} == {yaml, message}),
        else: assert(message(yaml) =~ message)
    end
  end

  test "flow collections that end after [ or a comma are unfinished" do
    for {yaml, position} <- [
          {"a: [", "line 1, col 5"},
          {"--- [", "line 1, col 6"},
          {"a: [1,", "line 1, col 7"},
          {"a: {b: [", "line 1, col 9"},
          {"a: [\n---\nb: 1\n", "line 1, col 5"},
          {"a: [\n...\nb: 1\n", "line 2, col 1"}
        ] do
      assert {yaml, message(yaml)} == {yaml, "Unfinished flow collection: #{position}"}
    end
  end

  test "a colon without a key is shown if it cannot be loaded" do
    for {yaml, position} <- [
          {": a", "line 1, col 1"},
          {":\n", "line 1, col 1"},
          {"- x\n- : a\n", "line 2, col 3"},
          {"-\n  : a", "line 2, col 3"}
        ] do
      assert {yaml, message(yaml)} ==
               {yaml, "Unexpected or unsupported \":\" without a key: #{position}"}
    end
  end

  test "invalid characters are shown with their position" do
    for {yaml, position} <- [
          {"\f", "line 1, col 1"},
          {"a: x\f", "line 1, col 5"},
          {"a: 日本\f\nb: 1", "line 1, col 6"},
          {"a: x\n\f", "line 2, col 1"},
          {"a: 1\n---\na: x\n\f", "line 4, col 1"},
          {"a: \"x\n  \f\"", "line 2, col 3"},
          {"a: [1,\n2, \f]", "line 2, col 4"}
        ] do
      assert {yaml, message(yaml)} == {yaml, "Invalid character found: #{position}"}
    end
  end

  test "a %TAG line without a prefix is shown" do
    for {yaml, line} <- [
          {"%TAG !e!\n---\na", 1},
          {"%TAG !e!", 1},
          {"%TAG !!\r\n---\na", 1},
          {"%YAML 1.2\n# b\n%TAG !e!\n---\na", 3}
        ] do
      assert {yaml, message(yaml)} ==
               {yaml, "Invalid tag prefix in TAG directive: line #{line}, col 1"}
    end
  end
end
