defmodule Exyaml.MissingCommaTest do
  # 「{...}」や「[...]」の中で、次のキーの前に「,」がない場合（#129、#134）
  use ExUnit.Case, async: true

  defp check_errors(sign, cases) do
    for {yaml, position} <- cases,
        yaml <- [yaml, yaml <> "\n", String.replace(yaml, "\n", "\r\n")] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Unexpected \"#{sign}\", a \",\" may be missing: #{position}"}
    end
  end

  defp check_loaded(cases) do
    for {yaml, loaded} <- cases,
        yaml <- [yaml, yaml <> "\n", String.replace(yaml, "\n", "\r\n")] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "a pair without a comma before it is an error" do
    check_errors(":", [
      {"{foo: 1\n bar: 2}", "line 2, col 5"},
      {"{a: 1 b: 2}", "line 1, col 8"},
      {"{a: 1,\n b: x\n c: 3}", "line 3, col 3"},
      {"k: {a: {b: 1\n  c: 2}}", "line 2, col 4"},
      {"[a: 1\n b: 2]", "line 2, col 3"},
      {"- [x, {a: 1 b: 2}]", "line 1, col 14"},
      {"{語: あ い: 2}", "line 1, col 8"},
      {"--- {a: 1 b: 2}", "line 1, col 12"},
      {"\uFEFF{a: 1 b: 2}", "line 1, col 8"}
    ])
  end

  test "a second colon after a key is an error" do
    check_errors(":", [
      {"{a: 1 : 2}", "line 1, col 7"},
      {"{a: \"x\" : 2}", "line 1, col 9"},
      {"{\"a\":\"x\":y}", "line 1, col 9"},
      {"{a: [x] : 2}", "line 1, col 9"},
      {"{a: 1\n : 2}", "line 2, col 2"},
      {"{a: \"x\" # ,\n : 2}", "line 2, col 2"},
      {"{a: :[b]}", "line 1, col 5"},
      {"[a: 1 : 2]", "line 1, col 7"},
      {"[a: \"x\"\n :y]", "line 2, col 2"},
      {"[? a : 1 : 2]", "line 1, col 10"}
    ])
  end

  test "a question mark without a comma before it is an error" do
    check_errors("?", [
      {"{a: ? b}", "line 1, col 5"},
      {"{a: [x] ? b : 2}", "line 1, col 9"},
      {"{a: \"x\"\n ? b}", "line 2, col 2"},
      {"{a, \"x\"\n ? b}", "line 2, col 2"},
      {"{a, [x]\n ? b}", "line 2, col 2"},
      {"{? ? a : 1}", "line 1, col 4"},
      {"[a: [x] ? b : 2]", "line 1, col 9"},
      {"[? ? a]", "line 1, col 4"}
    ])
  end

  test "an empty key after a comma is loaded" do
    check_loaded([
      {"{a: 1, : 2}", %{"a" => 1, nil => 2}},
      {"{a: 1,: 2}", %{"a" => 1, nil => 2}},
      {"{a: 1,\t: 2}", %{"a" => 1, nil => 2}},
      {"{a: 1,\n : 2}", %{"a" => 1, nil => 2}},
      {"{a: 1 # c\n , : 2}", %{"a" => 1, nil => 2}},
      {"{a: 1, # c\n\n : 2\n }", %{"a" => 1, nil => 2}},
      {"{a: [1],\n : 2}", %{"a" => [1], nil => 2}},
      {"{\"a\": \"x\",\n : 2}", %{"a" => "x", nil => 2}},
      {"{a: 1, &x : 2, !!str : 3}", %{"a" => 1, nil => 2, "" => 3}},
      # 1行目が短いと、2行目までyamerlが処理しない
      {"{a\n , b, : 2}", %{"a" => nil, "b" => nil, nil => 2}},
      {"- [\n a: 1, : 2]", [[%{"a" => 1}, %{nil => 2}]]},
      # 1行目の「:」を、2行目を読んでから処理する
      {"[{a: 1, : 2,\n b: 3}]", [%{"a" => 1, nil => 2, "b" => 3}]},
      {"[{a: 1, : 2,\n ? b}]", [%{"a" => 1, nil => 2, "b" => nil}]},
      {"{語: 1, : 2}", %{"語" => 1, nil => 2}},
      {"--- {a: 1, : 2}", %{"a" => 1, nil => 2}},
      {"\uFEFF{a: 1, : 2}", %{"a" => 1, nil => 2}},
      {"[a: 1, : 2]", [%{"a" => 1}, %{nil => 2}]},
      {"[a: 1,\n : 2]", [%{"a" => 1}, %{nil => 2}]},
      {"k: {a: {b: 1, : 2}, : 3}", %{"k" => %{"a" => %{"b" => 1, nil => 2}, nil => 3}}}
    ])
  end

  test "a question mark after a comma is loaded" do
    check_loaded([
      {"{a: 1, ? b}", %{"a" => 1, "b" => nil}},
      {"{a: 1,\n ? b : 2}", %{"a" => 1, "b" => 2}},
      {"{\n ? a : 1,\n ? b : 2\n }", %{"a" => 1, "b" => 2}},
      {"{a: \"x\", # c\n ? b\n : 2}", %{"a" => "x", "b" => 2}},
      {"[a: 1, ? b]", [%{"a" => 1}, %{"b" => nil}]}
    ])
  end

  # YAMLとしては不正だが、カンマを忘れたものではない
  test "an anchor, a tag or a byte order mark can be after the comma" do
    check_loaded([
      {"{a: 1, &x ? b}", %{"a" => 1, "b" => nil}},
      {"{a: 1, !!str ? b : 2}", %{"a" => 1, "b" => 2}},
      {"{a: 1,&x  !<tag:yaml.org,2002:str> ? b : 2}", %{"a" => 1, "b" => 2}},
      {"{a: 1,\n &x ? b}", %{"a" => 1, "b" => nil}},
      {"{a: 1, &x\n ? b}", %{"a" => 1, "b" => nil}},
      {"{a: 1,\n !!str # c\n ? b}", %{"a" => 1, "b" => nil}},
      {"{a: 1,\n &x\n !!str\n ? b}", %{"a" => 1, "b" => nil}},
      {"{a: 1,\n\uFEFF: 2}", %{"a" => 1, nil => 2}},
      {"{a: 1, \uFEFF : 2}", %{"a" => 1, nil => 2}},
      {"{a: 1,\uFEFF ? b}", %{"a" => 1, "b" => nil}},
      {"{a: 1,\n\uFEFF b: 2, : 3}", %{"a" => 1, "b" => 2, nil => 3}}
    ])

    check_errors("?", [
      {"{a: &x ? b}", "line 1, col 8"},
      {"{a: !!str\n ? b}", "line 2, col 2"},
      {"{a: &x\n ? b}", "line 2, col 2"},
      {"{a: \"x, &y\" ? b}", "line 1, col 13"},
      {"{a: 'x, !y' ? b}", "line 1, col 13"},
      {"{a: \"x\n , !\" ? b}", "line 2, col 7"}
    ])
  end

  test "a value directly after another value in a flow collection names the comma" do
    for {yaml, position} <- [
          {"{\n  \"a\": \"1\"\n  \"b\": 2\n}", "line 3, col 3"},
          {"{\"a\": \"1\" \"b\": 2}", "line 1, col 11"},
          {"{\"a\": \"1\"\"b\": 2}", "line 1, col 10"},
          {"{'a': '1' b: 2}", "line 1, col 11"},
          {"{\"a\" \"b\": 1}", "line 1, col 6"},
          {"{\"a\": [1]\n \"b\": 2}", "line 2, col 2"},
          {"[{a: 1}\n {b: 2}]", "line 2, col 2"},
          {"[\"a\" [b]]", "line 1, col 6"},
          {"[1 [2]]", "line 1, col 4"},
          {"k:\n- {a, \"b\"\n  c}", "line 3, col 3"},
          {"{\"a\" ? \"b\" \"c\"}", "line 1, col 12"},
          {"k: {a: 1, \"c\" ?d}", "line 1, col 15"},
          {"{\"a\": \"1\" \"c\"?d}", "line 1, col 11"},
          {"{\"a\": \"1\" \"c\" ?,}", "line 1, col 11"},
          {"{\"a\": \"1\" \"c\" ?}", "line 1, col 11"},
          {"{\"a\": \"1\" \"c\" ?[d]}", "line 1, col 11"},
          {"[\"a\" ? b]", "line 1, col 6"},
          {"k: {a: \"1\" \"c\" \"d\" ? e}", "line 1, col 12"},
          {"- {\"a\" \"b\"}\n-l: 1", "line 1, col 8"},
          {"k: [[1, 2] \"a\"]\nl: 1", "line 1, col 12"},
          {"a: 1\n---\n[\"a\" \"b\"]", "line 3, col 6"}
        ],
        yaml <- [yaml, yaml <> "\n", String.replace(yaml, "\n", "\r\n")] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Unexpected value after another value, a \",\" may be missing: #{position}"}
    end
  end

  test "a value directly after another value in a block collection is an error" do
    for {yaml, position} <- [
          {"\"a\" \"b\"", "line 1, col 5"},
          {"k: \"a\" b", "line 1, col 8"},
          {"- \"a\"\n  \"b\"", "line 2, col 3"},
          {"- [1] [2]", "line 1, col 7"},
          {"k: {a: \"b\"} \"c\"", "line 1, col 13"},
          {"- \"a\" \"b\"\n-l: 1", "line 1, col 7"},
          {"k:\n- [1] x\n-l: 1", "line 2, col 7"},
          {"[\"a\"] b", "line 1, col 7"}
        ],
        yaml <- [yaml, yaml <> "\n", String.replace(yaml, "\n", "\r\n")] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end

      assert {yaml, Exception.message(error)} ==
               {yaml, "Unexpected value after another value: #{position}"}
    end
  end

  test "a question mark after the first key without a value is an error" do
    check_errors("?", [
      {"{\"a\" ? b}", "line 1, col 6"},
      {"{'a ? x' ? b}", "line 1, col 10"},
      {"{[? b] ? c}", "line 1, col 8"},
      {"{{b: 1} ? c : d}", "line 1, col 9"},
      {"{\"a\"   ?\n b}", "line 1, col 8"},
      {"{&x \"a\" ? b}", "line 1, col 9"},
      {"a: 1\nb: {\n  \"c\" # d\n\n  ? d\n}", "line 5, col 3"},
      {"[x, {\"a\" ? b}]", "line 1, col 10"},
      {"[{x: 1, y: 2}, {\"a\" ? b}]", "line 1, col 21"}
    ])
  end

  # yamerlは、「?」の前の値を、その前の組の値に続くものとみなす
  test "a question mark after a later key without a value is an error" do
    check_errors("?", [
      {"{a: 1, \"c\" ? b}", "line 1, col 12"},
      {"{a: 1, [x, {y: z}] ? b}", "line 1, col 20"},
      {"{\"a\": {\"x\": 1}, \"c\" ? b}", "line 1, col 21"},
      {"{a: 1, \"c\"\n # d\n\n ? b}", "line 4, col 2"},
      {"k: {a: 1, \"c\" ? b}", "line 1, col 15"},
      {"k: {a: 1,\n [x]\n ? b\n}", "line 3, col 2"},
      {"k: {a: 1,\n \"c\"\n ?\n}", "line 3, col 2"},
      {"- [{a: 1, {x: y}   ? b}]", "line 1, col 20"}
    ])
  end

  test "a colon after a key on another line is loaded" do
    check_loaded([
      {"{a\n : 1}", %{"a" => 1}},
      {"{a: 1, b\n : 2}", %{"a" => 1, "b" => 2}},
      {"{a: 1, \"b\"\n : 2}", %{"a" => 1, "b" => 2}},
      {"{a: 1, ? b\n : 2}", %{"a" => 1, "b" => 2}},
      {"{a: 1, ? [b]\n : 2}", %{"a" => 1, ["b"] => 2}}
    ])
  end

  test "a colon or a question mark in text is kept" do
    check_loaded([
      {"{a: x ? y, b: http://c, d: e\n ? f}",
       %{"a" => "x ? y", "b" => "http://c", "d" => "e ? f"}},
      {"{a: 'x : y ? z', b: \"c\n : d\"}", %{"a" => "x : y ? z", "b" => "c : d"}},
      {"a: {b: 1}\n? c\n: d\n", %{"a" => %{"b" => 1}, "c" => "d"}}
    ])
  end
end
