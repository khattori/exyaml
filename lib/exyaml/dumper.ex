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
  @max_implicit_key 1024
  @yaml_sep "---"
  @yaml_seq "-"
  @yaml_key "?"
  @yaml_val ":"
  @yaml_txt "|"
  @yaml_txt_no_last_nl "|-"
  @yaml_tag_set "!!set"
  @yaml_tag_omap "!!omap"
  @yaml_tag_bin "!!binary"

  # YAMLの無限大と非数を読み込んだ結果のアトム
  @special_floats %{:"+inf" => ".inf", :"-inf" => "-.inf", :nan => ".nan"}

  # quoteしないと、nullや真偽値として読み込まれる文字列
  @other_type_words ~w(null Null NULL ~ true True TRUE false False FALSE)

  # この文字列で始まる場合は、quoteが必要
  @quote_prefixes [@sp, @tab, ",", ":,"] ++
                    ~w([ ] { } # & * ! | > ' " % @ `) ++
                    ~w(:[ :] :{ :}) ++
                    for(mark <- ~w(- ? --- ...), space <- [@sp, @tab], do: mark <> space)

  @spec dump(IO.device(), term()) :: :ok
  def dump(device, data) do
    IO.puts(device, do_dump(data, 0))
  end

  # StreamやEnumerable
  @spec dump_all(IO.device(), Enumerable.t()) :: :ok
  def dump_all(device, enumerable) do
    for data <- enumerable do
      # 変換に失敗したときに区切りだけが残らないように、変換してから一度に書き出す
      IO.puts(device, [@yaml_sep, @nl, do_dump(data, 0)])
    end

    :ok
  end

  defp do_dump(nil, _n), do: ""
  defp do_dump(data, _n) when is_boolean(data), do: Atom.to_string(data)

  defp do_dump(data, _n) when is_map_key(@special_floats, data), do: @special_floats[data]

  # ほかのアトムとURIは文字列として読み込まれるため、必要なら文字列と同じようにquoteする
  defp do_dump(data, n) when is_atom(data), do: data |> Atom.to_string() |> do_dump(n)
  defp do_dump(%URI{} = data, n), do: data |> URI.to_string() |> do_dump(n)
  defp do_dump(data, _n) when is_integer(data), do: Integer.to_string(data)
  defp do_dump(data, _n) when is_float(data), do: Float.to_string(data)
  defp do_dump(%Date{} = data, _n), do: Date.to_string(data)
  defp do_dump(%DateTime{} = data, _n), do: dump_datetime(data)
  defp do_dump(%NaiveDateTime{} = data, _n), do: NaiveDateTime.to_string(data)
  defp do_dump(%Time{} = data, _n), do: Time.to_string(data)
  #
  # リスト
  #
  defp do_dump([], _n), do: "[]"

  defp do_dump([_fst | _rest] = list, n) do
    if ordered_map?(list) do
      # 要素は1組だけのマップなので、値は「- 」の後のキーよりも、さらに1段深くする
      [
        @yaml_tag_omap
        | Enum.map(list, fn {key, val} ->
            [@yaml_seq, @sp, dump_key(key, n + 2), dump_val(val, n + 2)]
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
    [@yaml_tag_set | Enum.map(set, fn val -> [@yaml_key, @sp, dump_set_item(val, n + 1)] end)]
    |> Enum.intersperse([@nl, indent(n)])
  end

  #
  # 対応していない構造体
  #
  # RangeやStreamなどは要素を取り出せるため、辞書として扱うと、エラーにならずに誤った出力になる
  #
  defp do_dump(%module{}, _n),
    do: raise(ArgumentError, "cannot dump a struct of type #{inspect(module)}")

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
    cond do
      plain_word?(data) ->
        data

      printable?(data) ->
        case String.split(data, @nl) do
          [""] -> "''"
          [line] -> dump_line(line)
          lines -> if literal_block?(data), do: dump_lines(lines, n), else: JSON.encode!(data)
        end

      true ->
        case Base.encode64(data) |> wrap(n) do
          string when is_binary(string) -> "#{@yaml_tag_bin} #{string}"
          list -> [@yaml_tag_bin, @sp, @yaml_txt, @nl | list]
        end
    end
  end

  # DateTime.to_string/1は、UTC以外の場合に、YAMLの日時に含められないタイムゾーン名を付ける
  defp dump_datetime(%DateTime{utc_offset: utc, std_offset: std} = data) do
    # 秒を含む時差はYAMLで表せないため、UTCに換算する
    data = if rem(utc + std, 60) == 0, do: data, else: DateTime.shift_zone!(data, "Etc/UTC")
    data |> DateTime.to_iso8601() |> String.replace("T", " ", global: false)
  end

  #
  # キーワードリストや、!!omapを読み込んだ結果のような、キーと値の組だけのリストかどうか
  #
  defp ordered_map?(list), do: Enum.all?(list, &match?({_key, _val}, &1))

  #
  # 英字で始まり、英数字と「_」だけからなる、quoteが不要な文字列かどうか
  #
  # マップのキーに多い形なので、時間のかかるほかの判定を省くために先に調べる
  #
  defp plain_word?(<<c, rest::binary>> = word) when c in ?a..?z or c in ?A..?Z,
    do: word_chars?(rest) and word not in @other_type_words

  defp plain_word?(_string), do: false

  defp word_chars?(<<c, rest::binary>>)
       when c in ?a..?z or c in ?A..?Z or c in ?0..?9 or c == ?_,
       do: word_chars?(rest)

  defp word_chars?(rest), do: rest == ""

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
    line in @other_type_words or
      number?(line) or timestamp?(line)
  end

  # 正規表現は遅いため、数値になりうる文字で始まる場合だけ調べる
  defp number?(<<c, _rest::binary>> = line) when c in ~c"+-.0123456789" do
    line =~ ~r/^[-+]?(0x[0-9a-fA-F]*|0o[0-7]*|[0-9]*)$/ or
      line =~ ~r/^[-+]?(\.[0-9]+|[0-9]+(\.[0-9]*)?)([eE][-+]?[0-9]+)?$/ or
      line =~ ~r/^([-+]?\.(inf|Inf|INF)|\.(nan|NaN|NAN))$/
  end

  defp number?(_line), do: false

  # Exyaml 0.3.0以前は、日付を含むだけの文字列や、時刻で終わる文字列も日時と判定する
  # 古い版でも読めるように、これらもquoteする
  defp timestamp?(line) do
    String.contains?(line, ["-", ":"]) and
      line =~
        ~r/[0-9]{4}-[0-9]{2}-[0-9]{2}|[0-9]{2}:[0-9]{2}:[0-9]{2}$|^[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]+$/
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

  #
  # セットの要素を、「? 」の後に出力する
  #
  # yamerlは入れ子になった「? 」を読めないため、「? 」が必要な要素はフロー形式にする
  #
  defp dump_set_item(%MapSet{} = set, _n), do: dump_flow(set)

  defp dump_set_item(%{} = dict, n) when not is_struct(dict) do
    text = do_dump(dict, n)
    # 長いキーを、dump_key/2が「? 」で始めたかどうか
    explicit_key? = is_list(text) and Enum.any?(text, &match?([[@yaml_key | _] | _], &1))
    if explicit_key?, do: dump_flow(dict), else: text
  end

  defp dump_set_item(val, n), do: do_dump(val, n)

  #
  # マップのキーを1行で出力する
  #
  # yamerlは入れ子になった「? 」のキーを読めないため、複数行になるキーはフロー形式にする
  # 「? 」を付けないキーは、YAMLの仕様で1024文字までに制限されている
  #
  defp dump_key(key, n) do
    text = key_text(key, n)

    if byte_size(text) > @max_implicit_key,
      do: [@yaml_key, @sp, text, @nl, indent(n - 1)],
      else: text
  end

  # 値と同じ空文字にすると、行が「:」で始まり、yamerlが読めないことがある
  defp key_text(nil, _n), do: "null"

  defp key_text(key, n) do
    case do_dump(key, n) do
      string when is_binary(string) -> string
      _multi_line -> key |> dump_flow() |> IO.iodata_to_binary()
    end
  end

  #
  # フロー形式で1行に出力する
  #
  # フロー形式では「,」や括弧も区切りになるため、文字列は常にquoteする
  #
  defp dump_flow(nil), do: "null"
  defp dump_flow([]), do: "[]"

  defp dump_flow([_ | _] = list) do
    if ordered_map?(list) do
      pairs = Enum.map(list, fn pair -> ["{", dump_flow_pair(pair), "}"] end)
      [@yaml_tag_omap, " [", Enum.intersperse(pairs, ", "), "]"]
    else
      ["[", list |> Enum.map(&dump_flow/1) |> Enum.intersperse(", "), "]"]
    end
  end

  defp dump_flow(%MapSet{} = set) do
    items = Enum.map(set, fn val -> [@yaml_key, @sp, dump_flow(val)] end)
    [@yaml_tag_set, " {", Enum.intersperse(items, ", "), "}"]
  end

  defp dump_flow(%URI{} = uri), do: uri |> URI.to_string() |> dump_flow()

  defp dump_flow(%{} = dict) when not is_struct(dict) do
    ["{", dict |> Enum.map(&dump_flow_pair/1) |> Enum.intersperse(", "), "}"]
  end

  defp dump_flow(atom)
       when is_atom(atom) and not is_boolean(atom) and not is_map_key(@special_floats, atom),
       do: atom |> Atom.to_string() |> dump_flow()

  defp dump_flow(data) when is_binary(data) do
    if printable?(data),
      do: JSON.encode!(data),
      else: [@yaml_tag_bin, @sp, Base.encode64(data)]
  end

  defp dump_flow(data), do: do_dump(data, 0)

  defp dump_flow_pair({key, val}) do
    text = key |> dump_flow() |> IO.iodata_to_binary()

    if byte_size(text) > @max_implicit_key,
      do: [@yaml_key, @sp, text, " : ", dump_flow(val)],
      else: [text, ": ", dump_flow(val)]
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
  @spec printable?(binary()) :: boolean()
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
