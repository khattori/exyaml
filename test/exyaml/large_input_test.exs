defmodule Exyaml.LargeInputTest do
  # 大きな入力の読み込み時間
  use ExUnit.Case, async: true

  # 行が入力全体への参照のままだと、入力が約371KBを超えたときに、全メモリのGCが繰り返される
  @tag timeout: 8_000
  test "a large text with several long lines is loaded quickly" do
    line = String.duplicate("&a, ", 1_000)
    yaml = "k: {a: 1, " <> String.duplicate(line <> "\n  ", 200) <> "}\n"

    assert Exyaml.loads(yaml) == %{"k" => %{"a" => 1, nil => nil}}
  end
end
