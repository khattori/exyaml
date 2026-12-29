defmodule Exyaml.Dumper do
  @moduledoc ~S"""
  YAML emitter implementation
  """

  @cr "\r"
  @nl "\n"
  @sp " "
  @tab "\t"
  @bom "\uFEFF"
  @indent 2
  @wrap 76
  @yaml_sep "---"
  @yaml_seq "-"
  @yaml_key "?"
  @yaml_val ":"
  @yaml_txt "|"
  @yaml_txt_no_last_nl "|-"
  @yaml_tag_set "!!set"
  @yaml_tag_omap "!!omap"
  @yaml_tag_bin "!!binary"

  # この文字列で始まる場合は、quoteが必要
  @quote_prefixes [@sp, @tab, ",", ":,"] ++
                    ~w([ ] { } # & * ! | > ' " % @ `) ++
                    ~w(:[ :] :{ :}) ++
                    for(mark <- ~w(- ? --- ...), space <- [@sp, @tab], do: mark <> space)

  def dump(device, data) do
    IO.puts(device, do_dump(data, 0))
  end

  # StreamやEnumerable
  def dump_all(device, enumerable) do
    for data <- enumerable do
      IO.puts(device, @yaml_sep)
      dump(device, data)
    end

    :ok
  end

  defp do_dump(nil, _n), do: ""
  defp do_dump(data, _n) when is_atom(data), do: Atom.to_string(data)
  defp do_dump(data, _n) when is_integer(data), do: Integer.to_string(data)
  defp do_dump(data, _n) when is_float(data), do: Float.to_string(data)
  defp do_dump(%Date{} = data, _n), do: Date.to_string(data)
  defp do_dump(%DateTime{} = data, _n), do: DateTime.to_string(data)
  defp do_dump(%NaiveDateTime{} = data, _n), do: NaiveDateTime.to_string(data)
  defp do_dump(%Time{} = data, _n), do: Time.to_string(data)
  defp do_dump(%URI{} = data, _n), do: URI.to_string(data)
  #
  # リスト
  #
  defp do_dump([], _n), do: "[]"

  defp do_dump([_fst | _rest] = list, n) do
    if Keyword.keyword?(list) do
      [
        @yaml_tag_omap
        | Enum.map(list, fn {key, val} ->
            [@yaml_seq, @sp, dump_key(key, n + 1), dump_val(val, n + 1)]
          end)
      ]
    else
      Enum.map(list, fn val -> [@yaml_seq, @sp, do_dump(val, n + 1)] end)
    end
    |> Enum.intersperse([@nl, indent(n)])
  end

  #
  # セット
  #
  defp do_dump(%MapSet{map: map}, _n) when map_size(map) == 0, do: [@yaml_tag_set, @sp, "{}"]

  defp do_dump(%MapSet{} = set, n) do
    [@yaml_tag_set | Enum.map(set, fn val -> [@yaml_key, @sp, do_dump(val, n + 1)] end)]
    |> Enum.intersperse([@nl, indent(n)])
  end

  #
  # 辞書
  #
  defp do_dump(%{} = dict, _n) when dict == %{}, do: "{}"

  defp do_dump(%{} = dict, n) do
    Enum.map(dict, fn {key, val} -> [dump_key(key, n + 1), dump_val(val, n + 1)] end)
    |> Enum.intersperse([@nl, indent(n)])
  end

  #
  # 文字列だがそれ以外の型として解釈されそうな場合は、quoteして出力する
  #
  # indentが0（トップレベル）の場合はインデント量を1にする
  defp do_dump(data, 0) when is_binary(data), do: do_dump(data, 1)

  defp do_dump(data, n) when is_binary(data) do
    if printable?(data) do
      case String.split(data, @nl) do
        [""] -> "''"
        [line] -> dump_line(line)
        lines -> if literal_block?(data), do: dump_lines(lines, n), else: JSON.encode!(data)
      end
    else
      case Base.encode64(data) |> wrap(n) do
        string when is_binary(string) -> "#{@yaml_tag_bin} #{string}"
        list -> [@yaml_tag_bin, @sp, @yaml_txt, @nl | list]
      end
    end
  end

  #
  # 1行の文字列を、必要な場合だけquoteして出力する
  #
  defp dump_line(line) do
    cond do
      # CRは改行として扱われるため、エスケープできるダブルクォートを使う
      # JSONの文字列は、YAMLのダブルクォート文字列としても読める
      String.contains?(line, @cr) -> JSON.encode!(line)
      other_type?(line) or yaml_syntax?(line) -> "'" <> String.replace(line, "'", "''") <> "'"
      true -> line
    end
  end

  #
  # 複数行の文字列を、リテラルブロックとして出力する
  #
  defp dump_lines(lines, n) do
    # 最後に改行コードがある場合、最後の空文字要素を取り除く
    {header, lines} =
      case List.last(lines) do
        "" -> {@yaml_txt, List.delete_at(lines, -1)}
        _ -> {@yaml_txt_no_last_nl, lines}
      end

    [header | Enum.map(lines, fn line -> [@nl, indent(n), line] end)]
  end

  #
  # リテラルブロックで元の文字列を正しく表せるかどうか
  #
  # - CRは改行として扱われ、失われる
  # - 最初の空でない行が空白で始まると、その空白もインデントと解釈される
  #   （タブの場合は、libyamlでエラーになる）
  # - 末尾の改行は、1つしか残らない
  #
  defp literal_block?(data) do
    not String.contains?(data, @cr) and
      not (data |> String.trim_leading(@nl) |> String.starts_with?([@sp, @tab])) and
      not (data == @nl or String.ends_with?(data, @nl <> @nl))
  end

  #
  # quoteしないと文字列以外の型として読み込まれるかどうか（yamerlの判定に合わせる）
  #
  defp other_type?(line) do
    line in ~w(null Null NULL ~ true True TRUE false False FALSE) or
      number?(line) or timestamp?(line)
  end

  # 正規表現は遅いため、数値になりうる文字で始まる場合だけ調べる
  defp number?(<<c, _rest::binary>> = line) when c in ~c"+-.0123456789" do
    line =~ ~r/^[-+]?(0x[0-9a-fA-F]*|0o[0-7]*|[0-9]*)$/ or
      line =~ ~r/^[-+]?(\.[0-9]+|[0-9]+(\.[0-9]*)?)([eE][-+]?[0-9]+)?$/ or
      line =~ ~r/^([-+]?\.(inf|Inf|INF)|\.(nan|NaN|NAN))$/
  end

  defp number?(_line), do: false

  # yamerlは、日付を含むだけの文字列や、時刻で終わる文字列も日時と判定する
  defp timestamp?(line) do
    String.contains?(line, ["-", ":"]) and
      line =~ ~r/[0-9]{4}-[0-9]{2}-[0-9]{2}|[0-9]{2}:[0-9]{2}:[0-9]{2}$/
  end

  #
  # quoteしないとYAMLの構文として解釈されるかどうか
  #
  defp yaml_syntax?(line) do
    String.starts_with?(line, @quote_prefixes) or
      String.ends_with?(line, [@sp, @tab, @yaml_val]) or
      String.contains?(line, [": ", ":\t", " #", "\t#", @bom]) or
      line in ["-", "?", "---", "..."]
  end

  defp dump_key(key, n) do
    case do_dump(key, n) do
      string when is_binary(string) ->
        string

      # 複数行の文字列
      # yamerlは入れ子になった「? 」のキーを読めないため、quoteして1行にする
      [header | _] when header in [@yaml_txt, @yaml_txt_no_last_nl] ->
        JSON.encode!(key)

      # リストや辞書など。値と混ざらないように、改行で区切る
      list ->
        [@yaml_key, @sp, list, @nl, indent(n - 1)]
    end
  end

  defp dump_val(val, n) do
    case do_dump(val, n) do
      list when is_list(list) -> [@yaml_val, @nl, indent(n) | list]
      string when is_binary(string) -> [@yaml_val, @sp, string]
    end
  end

  defp indent(n), do: List.duplicate(@sp, n * @indent)

  @doc """
  Checks if a string contains only YAML printable characters.

  c-printable ::= #x9 | #xA | #xD | [#x20-#x7E]         /* 8 bit */
               | #x85 | [#xA0-#xD7FF] | [#xE000-#xFFFD] /* 16 bit */
               | [#x10000-#x10FFFF]                     /* 32 bit */

  ## Examples

      iex> Exyaml.Dumper.printable?("abc")
      true

      iex> Exyaml.Dumper.printable?("テスト")
      true

      iex> Exyaml.Dumper.printable?("abc" <> <<0>>)
      false

  """
  def printable?(string) when is_binary(string) do
    not String.contains?(string, ["\v", "\b", "\f", "\e", "\d", "\a"]) and
      String.printable?(string)
  end

  defp wrap("", _n), do: []

  defp wrap(string, n) do
    case String.split_at(string, @wrap) do
      {line, ""} ->
        line

      {line, rest} ->
        [
          indent(n),
          line,
          @nl
          | case wrap(rest, n) do
              string when is_binary(string) -> [indent(n), string]
              list -> list
            end
        ]
    end
  end
end
