defmodule Exyaml.YamerlNode do
  @moduledoc false
  # yamerlのノードの項目を、名前で読み書きする

  require Record

  include = Path.join(:code.lib_dir(:yamerl), "include")

  # yamerlの更新で項目の並びが変わったときに、このファイルもコンパイルし直す
  @external_resource Path.join(include, "yamerl_nodes.hrl")
  @external_resource Path.join(include, "internal/yamerl_constr.hrl")

  # 文字列のノード
  fields = Record.extract(:yamerl_str, from_lib: "yamerl/include/yamerl_nodes.hrl")
  Record.defrecordp(:yamerl_str, Keyword.keys(fields))

  # 組み立て中のノード
  # 定義はyamerl_constr.hrlにあるが、?MODULEを使っているため、それを読み込むモジュールから取り出す
  fields =
    Record.extract(:unfinished_node,
      from_lib: "yamerl/src/yamerl_node_map.erl",
      includes: [include]
    )

  Record.defrecordp(:unfinished_node, Keyword.keys(fields))

  # 入力の中の位置。[line: 行, column: 列]
  #
  # 組み立ての終わったノードは、どの種類も、先頭にモジュール、タグ、位置をこの順に持つ
  # yamerlの?NODE_PRESと同じように、yamerl_strの定義を、すべての種類に使う
  def pres(node), do: yamerl_str(node, :pres)

  # 組み立て中のノードの、続きのトークンを受け取るモジュールを変える
  def put_module(node, module), do: unfinished_node(node, module: module)
end
