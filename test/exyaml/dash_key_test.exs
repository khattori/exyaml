defmodule Exyaml.DashKeyTest do
  # 同じ深さのリストの後にある、「-」で始まるキー（#83）
  use ExUnit.Case, async: true

  # 「-」のないキーと、同じ結果になる
  defp check(cases) do
    for {yaml, loaded} <- cases, break <- ["\n", "\r\n"] do
      yaml = String.replace(yaml, "\n", break)
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end
  end

  test "a key that starts with a dash can follow a list at the same depth" do
    check([
      {"k:\n- a\n-l: 1\n", %{"k" => ["a"], "-l" => 1}},
      {"k:\n- a\n-l: 1", %{"k" => ["a"], "-l" => 1}},
      {"k:\n- a\n-1: 1\n", %{"k" => ["a"], -1 => 1}},
      {"k:\n- a\n--l: 1\n", %{"k" => ["a"], "--l" => 1}},
      {"k:\n- a\n-: 1\n", %{"k" => ["a"], "-" => 1}},
      {"k:\n- a\n-日: 1\n", %{"k" => ["a"], "-日" => 1}},
      {"k:\n- a\n- b\n-l:\n- c\n-m: 1\nn: 2\n",
       %{"k" => ["a", "b"], "-l" => ["c"], "-m" => 1, "n" => 2}},
      {"k:\n- a # c\n\n# d\n\n-l: 1\n", %{"k" => ["a"], "-l" => 1}},
      {"- k:\n  - a\n  -l: 1\n- 2\n", [%{"k" => ["a"], "-l" => 1}, 2]},
      {"k:\n- a:\n  - b\n  -l: 1\n-m: 1\n", %{"k" => [%{"a" => ["b"], "-l" => 1}], "-m" => 1}},
      {"? k\n:\n- a\n-l: 1\n", %{"k" => ["a"], "-l" => 1}}
    ])
  end

  test "the last item of the list can be of any kind" do
    check([
      {"k:\n-\n-l: 1\n", %{"k" => [nil], "-l" => 1}},
      {"k:\n- {a}\n-l: 1\n", %{"k" => [%{"a" => nil}], "-l" => 1}},
      {"k:\n- [a,\n  b]\n-l: 1\n", %{"k" => [["a", "b"]], "-l" => 1}},
      {"k:\n- - a\n-l: 1\n", %{"k" => [["a"]], "-l" => 1}},
      {"k:\n- a:\n-l: 1\n", %{"k" => [%{"a" => nil}], "-l" => 1}},
      {"k:\n- ? a\n-l: 1\n", %{"k" => [%{"a" => nil}], "-l" => 1}},
      {"k:\n- a\n  b\n-l: 1\n", %{"k" => ["a b"], "-l" => 1}},
      {"k:\n- 'a'\n-l: 1\n", %{"k" => ["a"], "-l" => 1}},
      {"k:\n- |-\n  t\n-l: 1\n", %{"k" => ["t"], "-l" => 1}},
      {"k:\n- !!str\n-l: 1\n", %{"k" => [""], "-l" => 1}},
      {"k:\n- &x\n-l: *x\n", %{"k" => [nil], "-l" => nil}},
      {"k:\n- &x a\n-l: *x\n", %{"k" => ["a"], "-l" => "a"}}
    ])
  end

  test "text that starts with a dash is not taken for a key" do
    check([
      {"k:\n- a\n  -l\n", %{"k" => ["a -l"]}},
      {"k:\n- \"a\n-l: 1\"\n", %{"k" => ["a -l: 1"]}},
      {"k:\n- [a,\n-l: 1]\n", %{"k" => [["a", %{"-l" => 1}]]}},
      {"k:\n- |-\n  t\n  -l: 1\n", %{"k" => ["t\n-l: 1"]}},
      {"k:\n- a\n- -l: 1\n", %{"k" => ["a", %{"-l" => 1}]}}
    ])
  end

  test "a value in a flow collection can start with a dash at the depth of the list" do
    check([
      {"k:\n- {a:\n-1}\n", %{"k" => [%{"a" => -1}]}},
      {"k:\n- {a: 1, b:\n-5, c: 2}\n", %{"k" => [%{"a" => 1, "b" => -5, "c" => 2}]}},
      {"- {a: &y\n-1, b: *y}\n", [%{"a" => -1, "b" => -1}]},
      {"- {a: !!str\n-1}\n", [%{"a" => "-1"}]},
      {"- [a:\n-1]\n", [[%{"a" => -1}]]}
    ])
  end

  test "a key that starts with a dash can follow a list used as a key" do
    check([
      {"?\n- a\n-l: 1\n", %{["a"] => nil, "-l" => 1}},
      {"- ?\n  - a\n  -l: 1\n", [%{["a"] => nil, "-l" => 1}]}
    ])
  end

  test "errors are the same as for other keys" do
    for {yaml, message} <- [
          {"k:\n- a\n-l: ]\n",
           "The sequence closing character doesn't match any opening character: line 3, col 5"},
          {"k:\n- a\n-l: *z\n", ~s(No anchor corresponds to alias "z": line 3, col 5)},
          {"k:\n- a\n-l: 1\nm: ]\n",
           "The sequence closing character doesn't match any opening character: line 4, col 4"},
          {"k:\n- a\n-l\n",
           "Expected sequence entry or mapping implicit key not found: line 3, col 1"},
          {"?\n- a\n-l: *y\n", ~s(No anchor corresponds to alias "y": line 3, col 5)},
          {"k:\n- !!int\n-l: 1\n", "Invalid integer: line 2, col 3"},
          {"k:\n- !!int\n-l\n", "Invalid integer: line 2, col 3"},
          {"k:\n- {a, \"b\"\n-l}\n",
           ~s(Unexpected "yamerl_scalar" token following a "yamerl_scalar" token: line 3, col 1)},
          {"k:\n- [a, &y\n-l: 1]\n", ~s(Key without "? " spans several lines: line 2, col 7)},
          {"- a\n-l: 1\n", "Invalid sequence: line 2, col 1"}
        ] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end
      assert {yaml, Exception.message(error)} == {yaml, message}
    end
  end
end
