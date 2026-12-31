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
    # 文字列の始まりの位置を示す
    assert_errors([
      {~S("\U00110000"), "line 1, col 1"},
      {~S("\UFFFFFFFF"), "line 1, col 1"},
      {~S("\uDE00"), "line 1, col 1"},
      {~S(!!str "\U00110000"), "line 1, col 7"},
      {~S("\U00110000": 1), "line 1, col 1"},
      {~S(!!set {"\U00110000"}), "line 1, col 8"},
      {~S(!!omap [{"\U00110000": 1}]), "line 1, col 10"},
      {"a: 1\nb:\n  - \"ok\"\n  - \"x\\U00110000\"\n", "line 4, col 5"},
      {"a: \"l1\n  l2 \\U00110000\"\n", "line 1, col 4"},
      {"- &x \"\\U00110000\"\n- *x\n", "line 1, col 6"}
    ])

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
