defmodule Exyaml.Timestamp do
  @moduledoc false
  # 日付と時刻を読み込むための、yamerlのノードモジュール
  #
  # yamerl_node_timestampは、日付を含むだけの文字列も日時と判定し、
  # 小数秒とタイムゾーンを無視するため、代わりに使う

  alias Exyaml.YamerlNode

  # yamerl_nodes.hrlのノードに合わせて、モジュール、タグ、位置をこの順に置く
  @type node_record :: {:exyaml_timestamp, module(), charlist(), list(), value()}
  @type value :: Date.t() | Time.t() | NaiveDateTime.t() | DateTime.t()

  @tag_uri ~c"tag:yamerl,2012:timestamp"

  def tags(), do: [@tag_uri]

  def node_pres(node), do: YamerlNode.pres(node)

  # タグもquoteもない文字列だけを調べる
  def try_construct_token(
        constr,
        node,
        {:yamerl_scalar, _line, _col, {:yamerl_tag, _, _, {:non_specific, ~c"?"}}, _style, _sub,
         text} = token
      ) do
    case parse_chars(text) do
      {:ok, value} -> {:finished, new_node(token, value)}
      :error -> keep_string(constr, node, token)
    end
  end

  def try_construct_token(_constr, _node, _token), do: :unrecognized

  # 速度のため、先頭の2文字で絞り込む
  defp parse_chars([c1, c2 | _] = text) when c1 in ?0..?9 and c2 in ?0..?9,
    do: text |> List.to_string() |> parse()

  defp parse_chars(_text), do: :error

  #
  # yamerl全体の設定でyamerl_node_timestampが有効な場合、このモジュールの後に呼ばれて、
  # 日付を含むだけの文字列なども日時と判定するため、ここで文字列に確定する
  #
  defp keep_string(constr, node, token) do
    if :yamerl_node_timestamp in :yamerl_app.get_param(:node_mods) and
         :yamerl_node_timestamp.try_construct_token(constr, node, token) != :unrecognized,
       do: :yamerl_node_str.construct_token(constr, node, token),
       else: :unrecognized
  end

  # yamerlが必須としている関数。独自のタグを明示した場合にだけ呼ばれる
  def construct_token(_constr, _node, {:yamerl_scalar, line, col, _, _, _, text} = token) do
    case parse_text(text) do
      {:ok, value} ->
        {:finished, new_node(token, value)}

      :error ->
        throw(
          {:yamerl_parsing_error, :error, ~c"Invalid timestamp", line, col, :not_a_timestamp,
           token, []}
        )
    end
  end

  # yamerl 0.10.0は、「\U00110000」のように、Unicodeにない文字のエスケープも受け入れる
  defp parse_text(text) do
    text |> List.to_string() |> parse()
  rescue
    UnicodeConversionError -> :error
  end

  defp new_node(token, value) do
    {:exyaml_timestamp, __MODULE__, @tag_uri, :yamerl_constr.get_pres_details(token), value}
  end

  @doc """
  Parses text that is a date, a time or both as a whole.

  Returns `:error` for other text and for dates and times that do not exist.
  """
  @spec parse(String.t()) :: {:ok, value()} | :error
  def parse(text) do
    regex =
      ~r/^(?:
        ([0-9]{4}-[0-9]{2}-[0-9]{2})
        (?:
          (?:[Tt]|[\ \t]+) ([0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]+)?)
          (?:[\ \t]* ([Zz]|[-+](?:[0-9]{4}|[0-9]{1,2}(?::[0-9]{2})?)))?
        )?
        | ([0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]+)?)
      )\z/x

    text = remove_zone_name(text)

    case Regex.run(regex, text, capture: :all_but_first) do
      [date] -> date |> Date.from_iso8601() |> result()
      [date, time] -> (date <> "T" <> time) |> NaiveDateTime.from_iso8601() |> result()
      [date, time, zone] -> (date <> "T" <> time <> offset(zone)) |> parse_utc()
      ["", "", "", time] -> time |> Time.from_iso8601() |> result()
      nil -> :error
    end
  end

  #
  # Exyaml 0.3.0以前は、UTC以外のDateTimeの時差の後ろに、「 JST Asia/Tokyo」のような名前を付けていた
  #
  # LMT（地方平均時）は、時差の秒が省かれていて正しい時刻が分からないため、対象外にする
  #
  # 「/」のない名前は、普通の単語と区別できるように、tzdataにあるものだけを認める
  #
  defp remove_zone_name(text) do
    regex =
      ~r/^([0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]+)?[-+][0-9]{2}:[0-9]{2})
        \ (?!LMT\ )[-+A-Z0-9]+
        \ (?:
          [\w+-]+(?:\/[\w+-]+)+
          | CET | CST6CDT | Cuba | EET | EST | EST5EDT | Egypt | Eire | GB | GB-Eire
          | GMT | GMT[-+]?0 | Greenwich | HST | Hongkong | Iceland | Iran | Israel | Jamaica
          | Japan | Kwajalein | Libya | MET | MST | MST7MDT | NZ | NZ-CHAT | Navajo | PRC
          | PST8PDT | Poland | Portugal | ROC | ROK | Singapore | Turkey | UCT | UTC
          | Universal | W-SU | WET | Zulu
        )\z/x

    Regex.replace(regex, text, "\\1")
  end

  defp result({:ok, value}), do: {:ok, value}
  defp result({:error, _reason}), do: :error

  # UTCに換算した結果、年が4桁で表せなくなる場合は、書き出しても読み戻せないため対象外にする
  defp parse_utc(text) do
    case DateTime.from_iso8601(text) do
      {:ok, %DateTime{year: year} = value, _offset} when year in 0..9999 -> {:ok, value}
      _ -> :error
    end
  end

  # 「+9」や「+0900」のような表記を、「+09:00」に揃える
  defp offset(zone) when zone in ["Z", "z"], do: "Z"

  defp offset(<<sign, rest::binary>>) do
    digits = String.replace(rest, ":", "")

    {hour, minute} =
      if byte_size(digits) <= 2, do: {digits, "00"}, else: String.split_at(digits, -2)

    case String.pad_leading(hour, 2, "0") <> ":" <> minute do
      # 「-00:00」は、DateTime.from_iso8601/1でエラーになる
      "00:00" -> "Z"
      offset -> <<sign>> <> offset
    end
  end
end
