defmodule Exyaml.IntNode do
  @moduledoc false
  # 整数を読み込むための、yamerlのノードモジュール
  #
  # yamerl 0.10.0のyamerl_node_intは、「+」や「0x」のように数字がなくても0にするため、
  # そのような文字列を、ここで先に処理する
  # 長い文字列も、速く変換するために、ここで処理する。ほかは、yamerlのモジュールに任せる

  alias Exyaml.YamerlNode

  @tag_uri ~c"tag:yaml.org,2002:int"

  @no_digits for sign <- [~c"", ~c"+", ~c"-"],
                 prefix <- [~c"", ~c"0x", ~c"0o"],
                 do: sign ++ prefix

  @invalid ~c"Invalid integer"

  # この文字数を超えたら、ここで変換する
  @max_yamerl_length 100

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

  # 整数でなければ、yamerlのyamerl_node_intに渡らないように、残る小数か文字列として処理する
  def try_construct_token(
        constr,
        node,
        {:yamerl_scalar, _line, _col, {:yamerl_tag, _, _, {:non_specific, ~c"?"}}, _style, _sub,
         [char | _] = text} = token
      )
      when char in ~c"+-0123456789" do
    with true <- long?(text),
         :error <- construct_long(token, text),
         :unrecognized <- :yamerl_node_float.try_construct_token(constr, node, token) do
      :yamerl_node_str.construct_token(constr, node, token)
    else
      false -> :unrecognized
      finished -> finished
    end
  end

  def try_construct_token(_constr, _node, _token), do: :unrecognized

  # タグ「!!int」を明示した場合に呼ばれる
  def construct_token(_constr, _node, {:yamerl_scalar, _, _, _, _, _, text} = token)
      when text in @no_digits,
      do: throw_error(token, @invalid)

  def construct_token(constr, node, {:yamerl_scalar, _, _, _, _, _, text} = token) do
    if long?(text) do
      with :error <- construct_long(token, text), do: throw_error(token, @invalid)
    else
      :yamerl_node_int.construct_token(constr, node, token)
    end
  end

  def construct_token(constr, node, token),
    do: :yamerl_node_int.construct_token(constr, node, token)

  defp throw_error({:yamerl_scalar, line, col, _, _, _, _} = token, message),
    do: throw({:yamerl_parsing_error, :error, message, line, col, :not_an_integer, token, []})

  defp long?(text), do: Enum.drop(text, @max_yamerl_length) != []

  # yamerl_node_intと同じ書き方だけを、整数にする
  defp construct_long(token, text) do
    {sign, unsigned} =
      case text do
        [?+ | rest] -> {1, rest}
        [?- | rest] -> {-1, rest}
        _ -> {1, text}
      end

    {base, digits} =
      case unsigned do
        [?0, ?x | rest] -> {16, rest}
        [?0, ?o | rest] -> {8, rest}
        _ -> {10, unsigned}
      end

    if Enum.all?(digits, &digit?(&1, base)) do
      pres = :yamerl_constr.get_pres_details(token)
      value = sign * List.to_integer(digits, base)
      {:finished, {:yamerl_int, :yamerl_node_int, @tag_uri, pres, value}}
    else
      :error
    end
  rescue
    # Erlangの整数の上限を超えた場合
    SystemLimitError -> throw_error(token, ~c"Integer too large")
  end

  defp digit?(char, 8), do: char in ?0..?7
  defp digit?(char, 10), do: char in ?0..?9
  defp digit?(char, 16), do: char in ?0..?9 or char in ?a..?f or char in ?A..?F
end
