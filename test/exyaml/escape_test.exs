defmodule Exyaml.EscapeTest do
  # ダブルクォートの中のエスケープ（#42）
  use ExUnit.Case, async: true

  defp assert_errors(cases) do
    for {yaml, position} <- cases do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Invalid escaped character: #{position}"}
    end
  end

  test "an escape with a character that is not hexadecimal is a ParseError" do
    # 「\」の位置を示す
    assert_errors([
      {~S("\x0x"), "line 1, col 2"},
      {~S("\x4"), "line 1, col 2"},
      {~S("\u12g4"), "line 1, col 2"},
      {~S("\U0000000g"), "line 1, col 2"},
      {~S(a: "日本 \n\x0x" # c), "line 1, col 10"},
      {~S([a, "\x41\x4"]), "line 1, col 10"},
      {~S("\x0x": 1), "line 1, col 2"},
      {"a: 1\nb: \"\\x0x\"\nc: ]\n", "line 2, col 5"},
      {"a: \"l1\n  l2 \\x0x\"\n", "line 2, col 6"},
      {"a: \"l1\r\n  l2 \\x0x\"\r\n", "line 2, col 6"},
      {"\"\\x4\n1\"", "line 1, col 2"},
      {"- &x 1\n- &y \"\\x0x\"\n", "line 2, col 7"}
    ])

    error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads_all("a: 1\n---\n\"\\x0x\"") end
    assert Exception.message(error) == "Invalid escaped character: line 3, col 2"
  end

  test "an escape for a character that does not exist in Unicode is a ParseError" do
    # 「\」の位置を示す（#113）
    assert_errors([
      {~S("\U00110000"), "line 1, col 2"},
      {~S("\UFFFFFFFF"), "line 1, col 2"},
      {~S("\uDE00"), "line 1, col 2"},
      {~S("\U0000DE00"), "line 1, col 2"},
      {~S(!!str "\U00110000"), "line 1, col 8"},
      {~S("\U00110000": 1), "line 1, col 2"},
      {~S(!!set {"\U00110000"}), "line 1, col 9"},
      {~S(!!omap [{"\U00110000": 1}]), "line 1, col 11"},
      {"a: 1\nb:\n  - \"ok\"\n  - \"x\\U00110000\"\n", "line 4, col 7"},
      {"a: \"l1\n  l2 \\U00110000\"\n", "line 2, col 6"},
      {"a: \"x\n  y\n  \\U00110000\"", "line 3, col 3"},
      {"a: \"x\n  \\uDC00z\"", "line 2, col 3"},
      {"a: \"x\r\n  \\uDC00z\"\r\n", "line 2, col 3"},
      {"- &x \"\\U00110000\"\n- *x\n", "line 1, col 7"}
    ])
  end

  test "the position is that of the first escape for a character that does not exist" do
    assert_errors([
      {~S("\uDE00\uDE01"), "line 1, col 2"},
      {~S("\uD83D\uDE00\uDE01"), "line 1, col 14"},
      {~S("\\\uDE00"), "line 1, col 4"},
      {~S("\\uD83D\uDE00"), "line 1, col 9"},
      {"\"\\uD83D\\\n\\uDE00\\uDE01\"", "line 2, col 7"},
      {~S("日本\x41\uDE00"), "line 1, col 8"},
      {~S(['\uDE00', "\\uDE00", \uDE00, "a\uDE00", "\uDE00"]), "line 1, col 33"},
      {"- !!null \"\\uDE00\"\n- \"a\n  \\uDE00\"\n", "line 3, col 3"},
      {"\"\\uDE00\n  \\uDE01\"", "line 1, col 2"},
      {"- \"\\uDE00\"\n- '\\uDE01'\n", "line 1, col 4"},
      {~s("#{String.duplicate("1", 200)}\\uDE00"), "line 1, col 202"},
      {~s("\\uDE00#{String.duplicate("1", 200)}"), "line 1, col 2"}
    ])

    error =
      assert_raise Exyaml.ParseError, fn -> Exyaml.loads_all("\"\\\\\"\n---\n\"a\\uDE00\"") end

    assert Exception.message(error) == "Invalid escaped character: line 3, col 3"
  end

  test "an escape that is cut off by the closing quote at the end of the input is a ParseError" do
    assert_errors([
      {~S(a: "\u12"), "line 1, col 5"},
      {~S("\u"), "line 1, col 2"},
      {~S("\U0011"), "line 1, col 2"},
      {~S(["\u1"]), "line 1, col 3"},
      {"a: \"l1\n  \\U0011\"\n", "line 2, col 3"}
    ])

    # 引用符が閉じていなければ、今までどおり、文字列の始まりの位置を示す
    for yaml <- [~S(a: "\u12), "a: \"\\u12\n", ~S(a: "\x4), ~S(a: "x\\)] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Unexpected end-of-stream while parsing flow scalar: line 1, col 4"}
    end
  end

  test "text like an escape outside of double quotes does not change other errors" do
    for {yaml, position} <- [{"*x\n!t\\uDC00\n", "col 1"}, {"- *x\n!t\\U00110000\n", "col 3"}] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "No anchor corresponds to alias \"x\": line 1, #{position}"}
    end
  end

  test "such an escape is a ParseError with each option for keys" do
    for keys <- [:strings, :existing_atoms] do
      assert_raise Exyaml.ParseError, fn -> Exyaml.loads(~S("\U00110000": 1), keys: keys) end
    end
  end

  test "such an escape is a ParseError in a value with the tag for timestamps, too" do
    for escape <- [~S(\U00110000), ~S(\uDE00), ~S(2020-01-01\U00110000)] do
      yaml = ~s(a: !<tag:yamerl,2012:timestamp> "#{escape}")
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end
      assert {yaml, Exception.message(error)} == {yaml, "Invalid timestamp: line 1, col 33"}
    end

    assert Exyaml.loads(~S(!<tag:yamerl,2012:timestamp> "\x32020-01-01")) == ~D[2020-01-01]
  end

  test "valid escapes are loaded" do
    for {yaml, loaded} <- [
          {~S("\x41\u3042\U0001F600"), "Aあ😀"},
          {~S("\uD83D\uDE00"), "😀"},
          {~S("\U0010FFFF"), <<0x10FFFF::utf8>>},
          {~S("\x00\0"), <<0, 0>>},
          {~S('\x0x'), ~S(\x0x)},
          {~S(\x0x), ~S(\x0x)}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end
end
