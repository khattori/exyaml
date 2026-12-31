defmodule Exyaml.IntNode do
  @moduledoc false
  # 整数を読み込むための、yamerlのノードモジュール
  #
  # yamerl 0.10.0のyamerl_node_intは、「+」や「0x」のように数字がなくても0にするため、
  # そのような文字列だけを、ここで先に処理する。ほかは、yamerlのモジュールに任せる

  alias Exyaml.YamerlNode

  @tag_uri ~c"tag:yaml.org,2002:int"

  @no_digits for sign <- [~c"", ~c"+", ~c"-"],
                 prefix <- [~c"", ~c"0x", ~c"0o"],
                 do: sign ++ prefix

  def tags(), do: [@tag_uri]

  def node_pres(node), do: YamerlNode.pres(node)

  # タグもquoteもない文字列だけを調べる。空の場合はnullなので、対象外にする
  def try_construct_token(
        constr,
        node,
        {:yamerl_scalar, _line, _col, {:yamerl_tag, _, _, {:non_specific, ~c"?"}}, _style, _sub,
         text} = token
      )
      when text != [] and text in @no_digits,
      do: :yamerl_node_str.construct_token(constr, node, token)

  def try_construct_token(_constr, _node, _token), do: :unrecognized

  # タグ「!!int」を明示した場合に呼ばれる
  def construct_token(_constr, _node, {:yamerl_scalar, line, col, _, _, _, text} = token)
      when text in @no_digits do
    throw(
      {:yamerl_parsing_error, :error, ~c"Invalid integer", line, col, :not_an_integer, token, []}
    )
  end

  def construct_token(constr, node, token),
    do: :yamerl_node_int.construct_token(constr, node, token)
end
