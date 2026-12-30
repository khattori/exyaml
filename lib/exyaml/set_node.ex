defmodule Exyaml.SetNode do
  @moduledoc false
  # タグ「!!set」を読み込むための、yamerlのノードモジュール
  #
  # 値がすべてnullのマッピングなので、組み立てはyamerl_node_mapに任せる

  # yamerl_nodes.hrlのノードに合わせて、モジュール、タグ、位置をこの順に置く
  @type node_record :: {:exyaml_set, module(), charlist(), list(), [tuple()]}

  @tag_uri ~c"tag:yaml.org,2002:set"

  def tags(), do: [@tag_uri]

  def node_pres(node), do: elem(node, 3)

  def construct_token(
        constr,
        :undefined,
        {:yamerl_collection_start, _line, _col, _tag, _style, :mapping} = token
      ) do
    {:unfinished, node, is_leaf} = :yamerl_node_map.construct_token(constr, :undefined, token)
    # 続きのトークンも、このモジュールで受け取る
    {:unfinished, put_elem(node, 1, __MODULE__), is_leaf}
  end

  def construct_token(_constr, :undefined, token) do
    throw(
      {:yamerl_parsing_error, :error, ~c"Invalid set", elem(token, 1), elem(token, 2), :not_a_set,
       token, []}
    )
  end

  def construct_token(constr, node, token) do
    with {:finished, {:yamerl_map, _module, _tag, pres, pairs}} <-
           :yamerl_node_map.construct_token(constr, node, token) do
      {:finished, {:exyaml_set, __MODULE__, @tag_uri, pres, Enum.map(pairs, &key/1)}}
    end
  end

  def construct_node(constr, node, child),
    do: :yamerl_node_map.construct_node(constr, node, child)

  defp key({key, value}) when elem(value, 0) == :yamerl_null, do: key

  # 値を黙って捨てないように、エラーにする
  defp key({_key, value}) do
    [line: line, column: col] = elem(value, 3)

    throw(
      {:yamerl_parsing_error, :error, ~c"Invalid set, the key has a value", line, col, :not_a_set,
       :undefined, []}
    )
  end
end
