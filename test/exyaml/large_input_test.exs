defmodule Exyaml.LargeInputTest do
  # 大きな入力の読み込み時間。ほかのテストの影響を受けないように、並行で実行しない
  use ExUnit.Case, async: false

  # StringIOが返す行が入力全体への参照のままだと、入力が約371KBを超えたときに、全メモリのGCが繰り返される
  # ファイルから読む行は参照にならないので、時間を比べれば、実行する環境の速さによらずに分かる
  @tag :tmp_dir
  test "a large text with long lines is loaded as fast as a file", %{tmp_dir: tmp_dir} do
    line = String.duplicate("&a, ", 1_000)
    yaml = "k: {a: 1, " <> String.duplicate(line <> "\n  ", 100) <> "}\n"
    path = Path.join(tmp_dir, "large.yml")
    File.write!(path, yaml)

    {file_time, from_file} = measure(fn -> Exyaml.load(path) end)
    {text_time, from_text} = measure(fn -> Exyaml.loads(yaml) end)

    assert from_file == %{"k" => %{"a" => 1, nil => nil}}
    assert from_text == from_file
    assert text_time < file_time * 3
  end

  # 一時的な停止の影響を受けないように、3回のうち最も短い時間を使う
  defp measure(fun) do
    runs = for _ <- 1..3, do: run(fun)
    Enum.min_by(runs, fn {time, _result} -> time end)
  end

  # 前の処理のメモリの影響を受けないように、別のプロセスで測る
  defp run(fun), do: fn -> :timer.tc(fun) end |> Task.async() |> Task.await(:infinity)
end
