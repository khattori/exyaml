defmodule Exyaml.YamerlNode do
  @moduledoc false
  # yamerlのノードに共通の項目を、名前で読み書きする
  #
  # どの種類のノードも、先頭にモジュール、タグ、位置をこの順に持つ
  # yamerlの?NODE_PRESなどと同じように、yamerl_strの定義を、すべての種類に使う

  require Record

  # yamerlの更新で項目の並びが変わったときに、このファイルもコンパイルし直す
  @external_resource Path.join([:code.lib_dir(:yamerl), "include", "yamerl_nodes.hrl"])

  fields = Record.extract(:yamerl_str, from_lib: "yamerl/include/yamerl_nodes.hrl")
  Record.defrecordp(:yamerl_str, Keyword.keys(fields))

  # 入力の中の位置。[line: 行, column: 列]
  def pres(node), do: yamerl_str(node, :pres)

  # ノードの続きのトークンを受け取るモジュールを変える
  def put_module(node, module), do: yamerl_str(node, module: module)
end
