defmodule Exyaml.EmptyFlowValueTest do
  # 空の値を含む「{...}」や「[...]」（#82）
  use ExUnit.Case, async: true

  defp check(cases) do
    for {yaml, loaded} <- cases, break <- ["\n", "\r\n"] do
      yaml = String.replace(yaml, "\n", break)
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "another key can follow a flow collection with an empty value" do
    a = %{"a" => nil}

    check([
      {"k:\n  {a}\nl: 1\n", %{"k" => a, "l" => 1}},
      {"k:\n  {a}\nl: 1", %{"k" => a, "l" => 1}},
      {"? k\n: {a}\nl: 1\n", %{"k" => a, "l" => 1}},
      {"k:\n  {a: }\nl: 1\n", %{"k" => a, "l" => 1}},
      {"k:\n  {a: , b: 1}\nl: 1\n", %{"k" => %{"a" => nil, "b" => 1}, "l" => 1}},
      {"k:\n  {? a}\nl: 1\n", %{"k" => a, "l" => 1}},
      {"k:\n  [v, !!str ]\nl: 1\n", %{"k" => ["v", ""], "l" => 1}},
      {"k:\n  [{a}, {b}]\nl: 1\n", %{"k" => [a, %{"b" => nil}], "l" => 1}},
      {"k:\n  [a: ]\nl: 1\n", %{"k" => [a], "l" => 1}},
      {"k:\n  - [a: ]\nl: 1\n", %{"k" => [[a]], "l" => 1}},
      {"k:\n  {a\n  }\nl: 1\n", %{"k" => a, "l" => 1}},
      {"k:\n  {a} # c\n\n# d\n\nl: 1\n", %{"k" => a, "l" => 1}},
      {"k:\n  {a}\n'l': 1\n", %{"k" => a, "l" => 1}},
      {"k:\n  {a}\n[l]: 1\n", %{"k" => a, ["l"] => 1}},
      {"k:\n  {a}\n!!str l: 1\n", %{"k" => a, "l" => 1}},
      {"k:\n  {a}\nl:\n  {a}\nm: 1\n", %{"k" => a, "l" => a, "m" => 1}},
      {"- k:\n    {a}\n  l: 1\n- 2\n", [%{"k" => a, "l" => 1}, 2]},
      {"k:\n  m:\n    {a}\n  n: 1\nl: 1\n", %{"k" => %{"m" => a, "n" => 1}, "l" => 1}}
    ])
  end

  test "a pair without braces can follow an empty value in a list" do
    a = %{"a" => nil}
    b = %{"b" => 1}

    for {items, loaded} <- [
          {"{a}, b: 1", [a, b]},
          {"{a},b: 1", [a, b]},
          {"{a: }, b: 1, c: 2", [a, b, %{"c" => 2}]},
          {"{a},\n   b: 1", [a, b]},
          {"{a},\n   {a},\n   b: 1", [a, a, b]},
          {"&x , {a},\n   {a},\n\n   {a}, [b]: 1", [nil, a, a, a, %{["b"] => 1}]},
          {"{a}, b: ", [a, %{"b" => nil}]},
          {"{a}, \"b\": 1", [a, b]},
          {"{a}, [b]: 1", [a, %{["b"] => 1}]},
          {"{a}, {b: 1}: {a}", [a, %{b => a}]},
          {"{a}, !!str b: 1", [a, b]},
          {"{a}, &y b: 1, *y", [a, b, "b"]},
          {"[a: ], b: 1", [[a], b]},
          {"[{a}], b: 1, {a}, b: 1", [[a], b, a, b]},
          {"{x: {a}}, b: 1", [%{"x" => a}, b]},
          {"{a, b: 1}, b: [{a}, b: 1]", [%{"a" => nil, "b" => 1}, %{"b" => [a, b]}]},
          {"&x , b: 1, *x", [nil, b, nil]},
          {"!!str , b: 1", ["", b]},
          {"&x !!str , b: 1", ["", b]},
          {"v, {a}, b: 1", ["v", a, b]}
        ] do
      check([
        {"[#{items}]", loaded},
        {"k: [#{items}]", %{"k" => loaded}},
        {"k: [#{items}]\nl: 1\n", %{"k" => loaded, "l" => 1}},
        {"- k: [#{items}]\n- l: 1", [%{"k" => loaded}, %{"l" => 1}]},
        {"k: {l: [#{items}]}", %{"k" => %{"l" => loaded}}},
        {"k: [[#{items}], b: 1]", %{"k" => [loaded, b]}}
      ])
    end
  end

  test "long lines after an empty value are loaded" do
    a = %{"a" => nil}
    text = String.duplicate("語 w", 30_000)
    items = Enum.map_join(1..300, ", ", &"{a}, #{String.duplicate("x", &1)}: #{&1}")
    loaded = Enum.flat_map(1..300, &[a, %{String.duplicate("x", &1) => &1}])

    check([
      {"k: [{a}, #{text}]", %{"k" => [a, text]}},
      {"k: [{a}, b: #{text}, {a}, c: #{text}]", %{"k" => [a, %{"b" => text}, a, %{"c" => text}]}},
      {"k: [#{items}]", %{"k" => loaded}}
    ])
  end

  test "an empty value at the end of the input can follow another empty value" do
    # the last characters are parsed at once
    for first <- ["&x", "{a}", "[a: ]", "!!str"], break <- ["", "\n", " ", "\n\n", " # c"] do
      value = hd(Exyaml.loads("- #{first}"))

      check([
        {"k:\n- #{first}\nl:#{break}", %{"k" => [value], "l" => nil}},
        {"k:\n  - #{first}\nl:#{break}", %{"k" => [value], "l" => nil}},
        {"k: [#{first} , l: ]#{break}", %{"k" => [value, %{"l" => nil}]}}
      ])
    end
  end

  # yamerl 0.10.0 does not stop if the input ends after ":" inside brackets
  @tag timeout: 10_000
  test "input that ends after a colon is unfinished" do
    for start <- [
          "k: [{a}, ",
          "k: [&x , ",
          "k: [!!str , ",
          "k: [{a},\n ",
          "- [[a: ], ",
          "k: {z: [{a}, "
        ],
        last <- ["b:", ":", "\"b\":", "[b]:", "&y b:"] do
      assert_raise Exyaml.ParseError, ~r/^Unfinished flow collection: /, fn ->
        Exyaml.loads(start <> last)
      end
    end
  end

  test "errors after an empty value show their position" do
    for {yaml, message} <- [
          {"k: [{a}, b: 1", "Unfinished flow collection: line 1, col 14"},
          {"k: [{a}, b: 1\n", "Unfinished flow collection: line 1, col 14"},
          {"k: [{a}, b: 1}", "line 1, col 14"},
          {"k: [{a}, b: *y]", "No anchor corresponds to alias \"y\": line 1, col 13"},
          {"k: [{a}, b: !!int z]", "Invalid integer: line 1, col 19"},
          {"k:\n- &x\nl: \"abc \\ud800\"\n", "Invalid UTF-16 surrogate pair: line 3, col 9"},
          {"k:\n  {a}\nl: \"abc \\ud800 \"\n", "Invalid UTF-16 surrogate pair: line 3, col 9"},
          {"k: [{a}, b: \"abc \\ud800 \"]", "Invalid UTF-16 surrogate pair: line 1, col 18"},
          {"- [1] x\n:[b]\n", "value after another value: line 1, col 7"},
          {"- {a} x\n:[b]\n", "value after another value: line 1, col 7"},
          {"- !!str !!int z\n:[b]\n", "the last one will be used: line 1, col 9"},
          {"- [1] x\n: 1", "value after another value: line 1, col 7"},
          {"- {a} x\n:\n", "value after another value: line 1, col 7"},
          {"- {a} x\n:", "value after another value: line 1, col 7"},
          {"- {a} x\n\n :", "value after another value: line 1, col 7"},
          {"- {a}\n%TAG ! x\n:[b]\n", "Missing \"...\" before a directive: line 2, col 1"},
          {"- {a}\nx\n:[b]\n", "implicit key not found: line 2, col 1"},
          {"- {a}\n:[b]\n", "without a key on the same line: line 2, col 1"},
          {"k: [{a}, b\n  c: 1]", "Key without \"? \" spans several lines: line 1, col 10"}
        ] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end
      assert {yaml, String.ends_with?(Exception.message(error), message)} == {yaml, true}
    end
  end

  test "tags, anchors and aliases are kept" do
    a = %{"a" => nil}

    check([
      {"k: !!map\n  {a}\nl: 1\n", %{"k" => a, "l" => 1}},
      {"k:\n  {a: !!str }\nl: 1\n", %{"k" => %{"a" => ""}, "l" => 1}},
      {"k: &x\n  {a}\nl: *x\n", %{"k" => a, "l" => a}},
      {"k:\n  &x {a}\nl: *x\n", %{"k" => a, "l" => a}},
      {"k:\n  {a: &x }\nl: *x\n", %{"k" => a, "l" => nil}},
      {"k: &x 1\nl:\n  {a}\nm: *x\n", %{"k" => 1, "l" => a, "m" => 1}},
      {"k:\n  {a}\n&x l: *x\n", %{"k" => a, "l" => "l"}}
    ])
  end

  test "errors show their position" do
    for {yaml, position} <- [
          {"{a}\nb: 1\n", "line 2, col 1"},
          {"k:\n  {a}\n  l: 1\n", "line 3, col 3"},
          {"k:\n  {a}\nl: 1\nm: ]\n", "line 4, col 4"},
          {"k:\n  {a}\nl: ]\n", "line 3, col 4"},
          {"k:\n  {a}\nl: *x\n", "line 3, col 4"}
        ] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end
      assert {yaml, String.ends_with?(Exception.message(error), ": " <> position)} == {yaml, true}
    end
  end

  test "a key with a tag can follow an empty value with a tag" do
    ab = %{"a" => "", "b" => 1}

    check([
      {"k: {a: !!str , !!str b: 1}\n", %{"k" => ab}},
      {"k: {a: !!str , &y !!str b: 1}\nl: *y\n", %{"k" => ab, "l" => "b"}},
      {"k: {a: !!str &x , &y !!seq [b]: *x}\nl: *y\n",
       %{"k" => %{"a" => "", ["b"] => ""}, "l" => ["b"]}},
      {"k: {a: !!str , !!str b}\n", %{"k" => %{"a" => "", "b" => nil}}},
      {"k: {a: !!str , !!str }\n", %{"k" => %{"a" => "", "" => nil}}},
      {"k: {a: !!str\n  , !!str b: 1}\n", %{"k" => ab}},
      {"k: {a: !\n  , !!str b: 1}\n", %{"k" => ab}},
      {"k: {a: !\n  &x , !!str b: *x}\n", %{"k" => %{"a" => "", "b" => ""}}},
      {"k: {a: !!str &x\n  , &y !!str b: 1}\n", %{"k" => ab}},
      {"k: {a: !<tag:yaml.org,2002:str> , !!str b: 1}\n", %{"k" => ab}},
      {"k: {a: !!str , b: !!str , !!str c: !!str , !!str d: 1}\n",
       %{"k" => %{"a" => "", "b" => "", "c" => "", "d" => 1}}},
      {"- k: {a: !!str , !!str b: 1}\n", [%{"k" => ab}]},
      {"--- {a: !!str , !!str b: 1}\n", ab},
      {"k: {a: !!str , ! b: 1}\n", %{"k" => ab}},
      # 前の行のタグが残っている場合
      {"k: !!map\n  {a: 1, !!str b: 1}\n", %{"k" => %{"a" => 1, "b" => 1}}},
      # 引用符の中の「, !」
      {"k: {a: !!str , 'x, !y': 1, c: !!str , !!str d: 1}\n",
       %{"k" => %{"a" => "", "x, !y" => 1, "c" => "", "d" => 1}}},
      {"k: {a: !!str , \"x,\\\n  !y  , !z\": 1, c: !!str , !!str d: 1}\n",
       %{"k" => %{"a" => "", "x,!y  , !z" => 1, "c" => "", "d" => 1}}},
      {"k: {a: !!str , 'x\n  !y , !z': 1, c: !!str , !!str d: 1}\n",
       %{"k" => %{"a" => "", "x !y , !z" => 1, "c" => "", "d" => 1}}}
    ])
  end

  test "two tags for one value are still an error" do
    for {yaml, col} <- [
          {"k: {a: !!str !!str b}", 14},
          {"k: {a: !!str , !!str !!str b}", 22},
          {"k: {a: !!str , !!str b: !!str !!str c}", 31}
        ] do
      assert_raise Exyaml.ParseError,
                   ~r/^Multiple tag properties .*: line 1, col #{col}$/,
                   fn -> Exyaml.loads(yaml) end
    end
  end

  # 行の長さに比例する時間で終わる
  @tag timeout: 20_000
  test "long lines with many tags are loaded" do
    pairs = Enum.map_join(1..3_000, ", ", &"a#{&1}: !!str , !!str b#{&1}: 1")
    assert %{"k" => map} = Exyaml.loads("k: {#{pairs}}")
    assert map_size(map) == 6_000
    assert map["a3000"] == ""
  end

  @tag timeout: 10_000
  test "long words with many exclamation marks are loaded" do
    text = String.duplicate("a!", 200_000) <> " x, !b"
    assert Exyaml.loads("k: [\"#{text}\", 1]") == %{"k" => [text, 1]}
  end
end
