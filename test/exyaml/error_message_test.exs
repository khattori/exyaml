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

  test "a list or a mapping with !!null is an error with and without a final line break" do
    for yaml <- ["a: !!null\n  -", "a: !!null\n  ?"], ending <- ["", "\n"] do
      assert {yaml, message(yaml <> ending)} == {yaml, "Invalid null: line 2, col 3"}
    end

    assert Exyaml.loads("- !!null\n-") == [nil, nil]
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

  test "an unfinished flow collection is shown instead of its valid last value" do
    for {yaml, position} <- [
          {"a: {!!bool true", "line 1, col 16"},
          {"a: {!!null ~", "line 1, col 13"},
          {"a: {!!float 1.5", "line 1, col 16"},
          {"k: &x 1\na: {*x", "line 2, col 7"},
          {"k: &x 1\na: {b: 1, *x\n", "line 2, col 13"}
        ] do
      assert {yaml, message(yaml)} == {yaml, "Unfinished flow collection: #{position}"}
    end
  end

  test "the first error is shown if an alias or a value causes another one" do
    for {yaml, message} <- [
          {"[1}*x", ~r/^A mapping closing character .*: line 1, col 3$/},
          {"{a: 1]*x", ~r/^A sequence closing character .*: line 1, col 6$/},
          {"[1}*日", ~r/^A mapping closing character .*: line 1, col 3$/},
          {"]*日", ~r/^The sequence closing character .*: line 1, col 1$/},
          {"[[]*x, }", ~r/^No anchor corresponds to alias "x": line 1, col 4$/},
          {"{a: !!bool x, b: 1]", ~r/^Invalid boolean: line 1, col 12$/},
          {"- &x 1\n- []*x ]", ~r/^Unexpected alias "x": line 2, col 5$/}
        ] do
      assert message(yaml) =~ message
    end
  end

  test "errors after a key without a value are shown with their cause" do
    for {yaml, message} <- [
          {"? a\nb: *日\n", "No anchor corresponds to alias \"日\": line 2, col 4"},
          {"k:\n  ? a\nb: *日\n", "No anchor corresponds to alias \"日\": line 3, col 4"},
          {"- 1\n*日\n!!str \n", "No anchor corresponds to alias \"日\": line 2, col 1"},
          {"? a\nb: [!!bool x]\n", "Invalid boolean: line 2, col 12"},
          {"? a\nb: !!null [1]\n", "Invalid null: line 2, col 11"}
        ] do
      assert {yaml, message(yaml)} == {yaml, message}
    end
  end

  test "a missing comma does not name an invalid character" do
    for {yaml, position} <- [
          {"{\"c\" ? d}", "line 1, col 6"},
          {"a: 1\nb: {\n  \"c\" ? d\n}\n", "line 3, col 7"}
        ] do
      assert {yaml, message(yaml)} ==
               {yaml, "Unexpected \"?\", a \",\" may be missing: #{position}"}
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
          {"-\n  : a", "line 2, col 3"},
          {"a\n: 1", "line 2, col 1"}
        ] do
      assert {yaml, message(yaml)} ==
               {yaml,
                "Unexpected or unsupported \":\" without a key on the same line: #{position}"}
    end
  end

  test "errors in text on several lines are shown where they occur" do
    for {yaml, message} <- [
          {"text: |\n  one\n  two\n  three\n bad: 1\n",
           "Invalid block scalar indentation: line 5, col 2"},
          {"a: >\r\n     x\r\n   y", "Invalid block scalar indentation: line 3, col 4"},
          {"- |2\n x\n", "Invalid block scalar indentation: line 2, col 2"},
          {"a: 1\n---\n? a\nb: &x |\n  x\n y\n",
           "Invalid block scalar indentation: line 6, col 2"},
          {"a: | x\n", "Invalid character in block scalar header: line 1, col 6"}
        ] do
      assert {yaml, message(yaml)} == {yaml, message}
    end
  end

  test "invalid surrogates are shown at the start of their escape" do
    for {yaml, position} <- [
          {~S("\uD800"), "line 1, col 2"},
          {~S(a: "日 \uD800z"), "line 1, col 7"},
          {~S(a: "\U0000D800z"), "line 1, col 5"},
          {"a: \"x\n  \\uD800z\"", "line 2, col 3"},
          {"a: \"x\r\n  \\uD83D\\u0041\"", "line 2, col 3"},
          # 正しい組の後
          {~S(a: "\uD83D\uDE00 \uD83Dx"), "line 1, col 18"},
          {~S(a: "\uD83D\uDE00\uD83Dx"), "line 1, col 17"},
          # 別のエスケープが続く場合
          {~S(a: "\uD800\n\n\n\tx"), "line 1, col 5"},
          {~S(a: "\uD83D\uD83D"), "line 1, col 5"},
          {"a: \"\\uD800\\\n  x\"", "line 1, col 5"},
          {"a: \"x\n  \\uD800\\\n  \\\n  x\"", "line 2, col 3"},
          {"a: 1\n---\n- \"\\uD83D\\uDE00\\uD800\\\n\n  x\"", "line 3, col 16"}
        ] do
      assert {yaml, message(yaml)} == {yaml, "Invalid UTF-16 surrogate pair: #{position}"}
    end
  end

  # 位置を調べるのは1回だけなので、数秒で終わる。エラーごとに調べると、1分近くかかる
  @tag timeout: 30_000
  test "the first of many invalid surrogates is shown" do
    text = "a: \"" <> String.duplicate("x", 20_000) <> String.duplicate("\\uD800y", 3_000) <> "\""
    assert message(text) == "Invalid UTF-16 surrogate pair: line 1, col 20005"

    list = "[" <> String.duplicate(~S("\uD800y", ), 1_000) <> "1]"
    assert message(list) == "Invalid UTF-16 surrogate pair: line 1, col 3"

    # 後に別のエラー（閉じていない引用符や括弧）が続く場合
    assert message(~S(a: "\uD800y)) == "Invalid UTF-16 surrogate pair: line 1, col 5"
    assert message(~S({a: "\uD800y", b: |x})) == "Invalid UTF-16 surrogate pair: line 1, col 6"
  end

  test "valid surrogates are loaded" do
    assert Exyaml.loads(~S("\uD83D\uDE00\uD83D\uDE01")) == "😀😁"
    assert Exyaml.loads("a: \"x\n  \\uD83D\\uDE00\"\nb: 1") == %{"a" => "x 😀", "b" => 1}
  end

  test "text without a closing quote is shown where it starts" do
    for yaml <- ["a: 'x\n  y", "a: \"x\nb: 1\nc: 2\n", "a: \"x\n  \\u12"] do
      assert {yaml, message(yaml)} ==
               {yaml, "Unexpected end-of-stream while parsing flow scalar: line 1, col 4"}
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
