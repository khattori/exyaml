defmodule Exyaml.ArgumentErrorTest do
  # yamerlの中でArgumentErrorになる入力（#49）
  use ExUnit.Case, async: true

  defp assert_errors(cases) do
    for {yaml, message} <- cases do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end
      assert {yaml, Exception.message(error)} == {yaml, message}
    end
  end

  test "an alias without an anchor is a ParseError for every name" do
    assert_errors([
      {"a: *b", ~s(No anchor corresponds to alias "b": line 1, col 4)},
      {"a: *é", ~s(No anchor corresponds to alias "é": line 1, col 4)},
      {"a: *日本", ~s(No anchor corresponds to alias "日本": line 1, col 4)},
      {"*日本", ~s(No anchor corresponds to alias "日本": line 1, col 1)},
      {"- &日 1\n- [*日, *😀]\n", ~s(No anchor corresponds to alias "😀": line 2, col 8)},
      {"*日 : 1\n", ~s(No anchor corresponds to alias "日": line 1, col 1)}
    ])
  end

  test "an alias at a wrong position is a ParseError" do
    assert_errors([
      {"a: &x 1\n*x\nk: 2\n", ~s(Unexpected alias "x": line 2, col 1)},
      {"a: &日 1\n*日\nk: 2\n", ~s(Unexpected alias "日": line 2, col 1)},
      {"&x a: 1\n*x\nb: 1\n", ~s(Unexpected alias "x": line 2, col 1)},
      {"a: &x 1\nb: 'c' *x\nd: 1\n", ~s(Unexpected alias "x": line 2, col 8)},
      {"- &x 1\n- {'a' *x}\n", ~s(Unexpected alias "x": line 2, col 8)},
      {"a:\n&y 'b' *y\nd: 1\n", ~s(Unexpected alias "y": line 2, col 8)},
      {"a: !!str\n&y !!str 'b' *y\nd: 1\n", ~s(Unexpected alias "y": line 2, col 14)}
    ])
  end

  test "a key after a flow collection with an empty value is a ParseError" do
    assert_errors([
      {"{a}\nb: 1", "Unexpected or unsupported text: line 2, col 1"},
      {"{a}\n\n# c\nb: 1\n", "Unexpected or unsupported text: line 4, col 1"},
      {"[a: ]\r\nb: 1\r\n", "Unexpected or unsupported text: line 2, col 1"},
      {"- {a}\nl: 1\n", "Unexpected or unsupported text: line 2, col 1"},
      {"k:\n  - {a}\n  b: 1\n", "Unexpected or unsupported text: line 3, col 3"},
      {"{a}\n'日 本' : 1\n", "Unexpected or unsupported text: line 2, col 1"},
      {"{a}\n&x b: 1\n", "Unexpected anchor \"x\" after a value: line 2, col 1"},
      # 「:」は、次の行を読むときに処理される
      {"{a}\nb:", "Unexpected or unsupported text: line 2, col 1"},
      {"{a}\nb:\n", "Unexpected or unsupported text: line 2, col 1"},
      {"{a}\nb :\r\n\r\nc: 1\r\n", "Unexpected or unsupported text: line 2, col 1"},
      {"[a: ]\nb:\n\n", "Unexpected or unsupported text: line 2, col 1"}
    ])

    # 正しいYAMLだが、読み込めない（#82）
    assert_errors([
      {"k:\n  {a}\nl: 1\n", "Unexpected or unsupported text: line 3, col 1"},
      {"? k\n: {a}\nl: 1\n", "Unexpected or unsupported text: line 3, col 1"}
    ])

    error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads_all("x: 1\n---\n{a}\nb: 1") end
    assert Exception.message(error) == "Unexpected or unsupported text: line 4, col 1"
  end

  test "an earlier error is not hidden" do
    mapping = "A mapping closing character is used to close a sequence collection"
    sequence = "A sequence closing character is used to close a mapping collection"

    assert_errors([
      {"[a: }\n", "#{mapping}: line 1, col 5"},
      {"[a: }\nb: 1\n", "#{mapping}: line 1, col 5"},
      {"[a: }\nb:\n", "#{mapping}: line 1, col 5"},
      {"x: 1\ny:\n  - [a, {b]]\nz: 1\n", "#{sequence}: line 3, col 11"}
    ])
  end

  test "unknown directives are ignored for every name" do
    for {yaml, docs} <- [
          {"%FOO x\n---\na", ["a"]},
          {"%日本 x\n---\na", ["a"]},
          {"%é日 日本\n---\na", ["a"]},
          {"%日本\n---\na", ["a"]},
          {"%日本\u3000x\n---\na", ["a"]},
          {"%日\u00A0本\tx\n---\na", ["a"]},
          {"%😀 x\r\n---\r\na", ["a"]},
          {"\uFEFF%日本 x\n---\na", ["a"]},
          {"# c\n\n%日本 x\n---\na", ["a"]},
          {"%YAML 1.2\n%日本 x\n%字 y\n---\na", ["a"]},
          {"a\n...\n%日本 x\n---\nb", ["a", "b"]}
        ] do
      assert {yaml, Exyaml.loads_all(yaml)} == {yaml, docs}
    end

    assert_errors([
      {"%日本 x\n---\na: ]\n",
       "The sequence closing character doesn't match any opening character: line 3, col 4"}
    ])
  end

  test "text that looks like a directive is not changed" do
    for {yaml, loaded} <- [
          {"a\n%日本 x\n", "a %日本 x"},
          {"? k\n%日本: 1", %{"k" => nil, "%日本" => 1}},
          {"'a\n%日本 x'\n", "a %日本 x"},
          {"--- |\n%日本 x\n", "%日本 x\n"},
          {"[a,\n%日本 x]\n", ["a", "%日本 x"]},
          {"- &x a\n- [*x,\n%日本 : 1]\n", ["a", ["a", %{"%日本" => 1}]]}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end
end
