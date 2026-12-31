defmodule Exyaml.OmapNode do
  @moduledoc false
  # タグ「!!omap」を読み込むための、yamerlのノードモジュール
  #
  # 1組だけのマッピングを並べたシーケンスなので、組み立てはyamerl_node_seqに任せる

  alias Exyaml.YamerlNode

  # yamerl_nodes.hrlのノードに合わせて、モジュール、タグ、位置をこの順に置く
  @type node_record :: {:exyaml_omap, module(), charlist(), list(), [{tuple(), tuple()}]}

  @tag_uri ~c"tag:yaml.org,2002:omap"

  def tags(), do: [@tag_uri]

  def node_pres(node), do: YamerlNode.pres(node)

  def construct_token(
        constr,
        :undefined,
        {:yamerl_collection_start, _line, _col, _tag, _style, :sequence} = token
      ) do
    {:unfinished, node, is_leaf} = :yamerl_node_seq.construct_token(constr, :undefined, token)
    # 続きのトークンも、このモジュールで受け取る
    {:unfinished, YamerlNode.put_module(node, __MODULE__), is_leaf}
  end

  def construct_token(_constr, :undefined, token) do
    [line: line, column: col] = :yamerl_constr.get_pres_details(token)

    throw(
      {:yamerl_parsing_error, :error, ~c"Invalid ordered map", line, col, :not_an_ordered_map,
       token, []}
    )
  end

  def construct_token(constr, node, token) do
    with {:finished, {:yamerl_seq, _module, _tag, pres, entries, _count}} <-
           :yamerl_node_seq.construct_token(constr, node, token) do
      {:finished, {:exyaml_omap, __MODULE__, @tag_uri, pres, Enum.map(entries, &pair/1)}}
    end
  end

  def construct_node(constr, node, child),
    do: :yamerl_node_seq.construct_node(constr, node, child)

  defp pair({:yamerl_map, _module, _tag, _pres, [pair]}), do: pair

  defp pair(entry) do
    [line: line, column: col] = YamerlNode.pres(entry)
    message = ~c"Invalid ordered map, an entry must be a mapping with one key"

    throw(
      {:yamerl_parsing_error, :error, message, line, col, :not_an_ordered_map, :undefined, []}
    )
  end
end
