defmodule Exyaml.PropertyTest do
  # 付ける値のない位置に書かれた、タグとアンカー（#94）
  use ExUnit.Case, async: true

  defp assert_errors(cases) do
    for {yaml, message} <- cases do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads(yaml) end
      assert {yaml, Exception.message(error)} == {yaml, message}
    end
  end

  test "a tag or anchor after a value is a ParseError" do
    assert_errors([
      {"- 'b' !!str\n- 1", "Unexpected tag after a value: line 1, col 7"},
      {"- 'b' !!str", "Unexpected tag after a value: line 1, col 7"},
      {"- 'b' !<tag:yaml.org,2002:str>\n- 1", "Unexpected tag after a value: line 1, col 7"},
      {"- 'b'\n  !!str\n- 1", "Unexpected tag after a value: line 2, col 3"},
      {"- 'b' &y\n- c\n- *y", "Unexpected anchor \"y\" after a value: line 1, col 7"},
      {"- 'b' &日本 # c\n- c", "Unexpected anchor \"日本\" after a value: line 1, col 7"},
      {"- 'b' &y !!str\n- 1", "Unexpected anchor \"y\" after a value: line 1, col 7"},
      {"- \"' !b\" !!str\n- 1", "Unexpected tag after a value: line 1, col 10"},
      {"- '[] &b' &y\n- 1", "Unexpected anchor \"y\" after a value: line 1, col 11"},
      {"- ['b'&y , 1]", "Unexpected anchor \"y\" after a value: line 1, col 7"},
      {"  - 1\n&x", "Unexpected anchor \"x\" after a value: line 2, col 1"},
      {"{'b' !<tag:yaml.org,2002:str>: 1}", "Unexpected tag after a value: line 1, col 6"},
      {"- &x: 1\n- {*x: &y , b: 2}", "Unexpected anchor \"y\" after a value: line 2, col 8"},
      {"- 'b' &\n- 1", "Unexpected anchor \"\" after a value: line 1, col 7"},
      {"- [1] !!str\n- 2", "Unexpected tag after a value: line 1, col 7"},
      {"- {a: 1} &y\n- 2", "Unexpected anchor \"y\" after a value: line 1, col 10"},
      {"a: 'b' &y\nc: 1", "Unexpected anchor \"y\" after a value: line 1, col 8"},
      {"a: 'b'\n  &y\nc: 1", "Unexpected anchor \"y\" after a value: line 2, col 3"},
      {"a: 'b'\n!!str\nc: 1", "Unexpected tag after a value: line 2, col 1"},
      {"a: &y {} !!str\nb: 1", "Unexpected tag after a value: line 1, col 10"},
      {"a: &y {} &z\nb: 1", "Unexpected anchor \"z\" after a value: line 1, col 10"},
      {"&y {} &z", "Unexpected anchor \"z\" after a value: line 1, col 7"},
      {"a: &y [1] &z\nb: 1", "Unexpected anchor \"z\" after a value: line 1, col 11"},
      {"['b' !!str , 1]", "Unexpected tag after a value: line 1, col 6"},
      {"['b'\n  !!str , 1]", "Unexpected tag after a value: line 2, col 3"},
      {"{a: 'b' !!str , c: 1}", "Unexpected tag after a value: line 1, col 9"},
      {"{a: 1, 'b' !!str : 1}", "Unexpected tag after a value: line 1, col 12"},
      {"{a: 1, [b] &y : 1}", "Unexpected anchor \"y\" after a value: line 1, col 12"},
      {"- &x 1\n- [*x !!str , 2]", "Unexpected tag after a value: line 2, col 7"},
      {"- &x 1\n- *x &y\n- 2", "Unexpected anchor \"y\" after a value: line 2, col 6"},
      {"- &x 1\n- [*x &y 'b']", "Unexpected anchor \"y\" after a value: line 2, col 7"},
      {"- &x 1\n- ['b' &y *x]", "Unexpected anchor \"y\" after a value: line 2, col 8"},
      {"--- 'b' !!str", "Unexpected tag after a value: line 1, col 9"}
    ])
  end

  test "a tag or anchor before an alias is a ParseError" do
    assert_errors([
      {"- &x 1\n- !!str *x\n- 2", "Unexpected tag before alias \"x\": line 2, col 3"},
      {"- &x 1\n- &y *x\n- 2", "Unexpected anchor \"y\" before alias \"x\": line 2, col 3"},
      {"- &x 1\n- &y !!str *x\n- 2", "Unexpected anchor \"y\" before alias \"x\": line 2, col 3"},
      {"- &x 1\n- !!str\n  *x\n- 2", "Unexpected tag before alias \"x\": line 2, col 3"},
      {"- &x 1\n- [!!str *x, 2]", "Unexpected tag before alias \"x\": line 2, col 4"},
      {"- &x 1\n- {a: &y *x, b: 2}", "Unexpected anchor \"y\" before alias \"x\": line 2, col 7"},
      {"- &x 1\n- !!str *x : 2", "Unexpected tag before alias \"x\": line 2, col 3"},
      {"a: &x 1\nb: !!str *x\nc: 2", "Unexpected tag before alias \"x\": line 2, col 4"},
      {"- &x 1\n- !<tag:yaml.org,2002:str> *x\n- 2",
       "Unexpected tag before alias \"x\": line 2, col 3"},
      {"- &x 1\n- &y !<tag:yaml.org,2002:str> *x\n- 2",
       "Unexpected anchor \"y\" before alias \"x\": line 2, col 3"},
      {"- &x 1\n- {\"a\":&y *x , b: 2}",
       "Unexpected anchor \"y\" before alias \"x\": line 2, col 8"},
      {"- &x 1\n- [\"a\":!!str *x , 2]", "Unexpected tag before alias \"x\": line 2, col 8"},
      {"- &x 1\n- {\"' !d\":!<tag:yaml.org,2002:str> *x }",
       "Unexpected tag before alias \"x\": line 2, col 11"},
      {"- &x 1\n- {!!str\n  *x : 2}", "Unexpected tag before alias \"x\": line 2, col 4"},
      {"- &x 1\n- {b: !!str\n  *x : 2}", "Unexpected tag before alias \"x\": line 2, col 7"},
      {"- &x 1\n- {b: 1, !!str\n  *x : 2}", "Unexpected tag before alias \"x\": line 2, col 10"},
      {"- &x 1\n- {b: &y ,\n  &z *x : 2}",
       "Unexpected anchor \"z\" before alias \"x\": line 3, col 3"},
      {"- &x 1\n- [&y\n  *x : 2]", "Unexpected anchor \"y\" before alias \"x\": line 2, col 4"}
    ])
  end

  test "a missing space after an alias key is reported as such" do
    assert_errors([
      {"- &x 1\n- !!map\n  *x: 2", "No anchor corresponds to alias \"x:\": line 3, col 3"},
      {"- &x 1\n- {*x: !!str 'b'}", "No anchor corresponds to alias \"x:\": line 2, col 4"}
    ])
  end

  test "a misplaced alias is reported instead of the tag or anchor near it" do
    assert_errors([
      {"a: &x 1\nb: &y\n*x\n", "Unexpected alias \"x\": line 3, col 1"},
      {"a: &x 1\nb: &y\n*x\nc: 2", "Unexpected alias \"x\": line 3, col 1"},
      {"- &x 1\n- !!str\n*x\n", "Unexpected alias \"x\": line 3, col 1"},
      {"- &x 1\n- 'a' *x &y", "Unexpected alias \"x\": line 2, col 7"},
      {"- &x 1\n- [['a'] *x !!str ]", "Unexpected alias \"x\": line 2, col 10"},
      {"- &x 1\n- ['a', *x &y ]", "Unexpected anchor \"y\" after a value: line 2, col 12"}
    ])
  end

  # 長さの2乗の時間がかかると、数秒から数十秒になる
  test "long lines without spaces are checked quickly" do
    for text <- ["a*b&c'!d", "'!", "*b", ":!"] do
      string = String.duplicate(text, div(160_000, byte_size(text)))
      task = Task.async(fn -> Exyaml.loads("k: \"#{string}\"") end)
      assert {:ok, loaded} = Task.yield(task, 3000) || Task.shutdown(task, :brutal_kill)
      assert loaded == %{"k" => string}
    end
  end

  test "tags and anchors in the right places are loaded" do
    for {yaml, loaded} <- [
          {"a: 'b'\n!!str 1: 2", %{"a" => "b", "1" => 2}},
          {"a: 'b'\n!<tag:yaml.org,2002:str> 1: 2", %{"a" => "b", "1" => 2}},
          {"a: 'b'\n&y \"c &d e\": *y", %{"a" => "b", "c &d e" => "c &d e"}},
          {"a: 'b'\n&y c: *y", %{"a" => "b", "c" => "c"}},
          {"a: 'b'\n&y !!str 1: *y", %{"a" => "b", "1" => "1"}},
          {"a:\n  b: [1]\n  &y c: 1\n!!str 2: *y", %{"a" => %{"b" => [1], "c" => 1}, "2" => "c"}},
          {"a:\n- 'b'\n!!str 1: 2", %{"a" => ["b"], "1" => 2}},
          {"a: 'b'\n!!null : 1", %{"a" => "b", nil => 1}},
          {"['b', !!str 1, &y , !!str ]", ["b", "1", nil, ""]},
          {"['b',\n  !!str 1]", ["b", "1"]},
          {"{a: 'b', !!str 1: 2, &y !!str 3: *y}", %{"a" => "b", "1" => 2, "3" => "3"}},
          {"{a: 'b',\n  !!str 1: 2}", %{"a" => "b", "1" => 2}},
          {"- &x 1\n- !!map\n  *x : 2", [1, %{1 => 2}]},
          {"- &x 1\n- a: !!str\n  *x : 2", [1, %{"a" => "", 1 => 2}]},
          {"- !!str\n- &x\n- *x", ["", nil, nil]},
          {"? t\n  a\n: &x", %{"t a" => nil}},
          {"- &x 1\n- {k: &y ,\n  *x }", [1, %{"k" => nil, 1 => nil}]},
          {"- &x 1\n- {k: !!str ,\n  *x\n  : 2}", [1, %{"k" => "", 1 => 2}]},
          {"- &x 1\n- {k: !!str , *x : 2}", [1, %{"k" => "", 1 => 2}]},
          {"- &x 1\n- !!set {a: !!null ,\n  *x }", [1, MapSet.new(["a", 1])]},
          {"- &x 1\n- [&y ,\n  *x ]", [1, [nil, 1]]},
          {"- b !!str\n- \"c ' !!str\n  !!str\" # 'c' !!str", ["b !!str", "c ' !!str !!str"]},
          {"- |\n  'b' &y\n  !!str\n- 1", ["'b' &y\n!!str\n", 1]}
        ] do
      assert {yaml, Exyaml.loads(yaml)} == {yaml, loaded}
    end

    assert Exyaml.loads_all("--- 'a'\n--- !!str 1") == ["a", "1"]
  end
end
