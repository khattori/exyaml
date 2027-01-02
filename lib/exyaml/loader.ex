defmodule Exyaml.Loader do
  require Record

  @on_load :init

  # yamerlの内部の状態（Erlangのレコード）を、項目の名前で読み書きするための定義
  #
  # yamerl_parser: パーサー、yamerl_constr: トークンから値を作る処理の状態
  # bcoll: ブロック形式のコレクション、fcoll: フロー形式のコレクション
  # impl_key: 「:」が続けばキーになる、キーの候補
  for {file, names} <- [
        {"yamerl_parser.hrl", [:yamerl_parser, :bcoll, :fcoll, :impl_key]},
        {"yamerl_constr.hrl", [:yamerl_constr]}
      ],
      name <- names do
    # yamerlの更新で項目の並びが変わったときに、このファイルもコンパイルし直す
    @external_resource Path.join([:code.lib_dir(:yamerl), "include/internal", file])
    fields = Record.extract(name, from_lib: "yamerl/include/internal/" <> file)

    # 必要なのは項目の並びだけなので、既定値は使わない。Elixirで扱えない既定値もある
    Record.defrecordp(name, Keyword.keys(fields))
  end

  # エラーの位置を示すための、読み込み元の情報
  @type source :: {:file, String.t()} | :string

  # マップと!!omapのキーの変換方法
  @type keys :: :strings | :existing_atoms

  # --- *\n
  # ... *\n   ドキュメントの終わり
  # - すでに終わった後に空行は無視される
  # - 終わった後に ...\nは無視される
  # - 終わった後に ---\n は開始となる
  # - 終わった後に上記以外も開始となる
  # ---
  #
  @re_document_sep ~r/^---(?:\s|\z)/
  @re_document_end ~r/^\.\.\.\s*\n/
  @re_document_end_comment ~r/^\.\.\.\s+#/

  #
  # Yamerl初期化
  #
  def init(), do: Application.ensure_loaded(:yamerl)

  # yamerlの全体の設定は変えずに、日時やタグを認識するモジュールをパーサごとに指定する
  #
  # 重複したキーを残すのは、!!setと!!omapで、値が失われる前にエラーにするため
  # ふつうのマップでは、今までどおり最後の値を使う
  @parser_options [
    detailed_constr: true,
    keep_duplicate_keys: true,
    node_mods: [Exyaml.Timestamp, Exyaml.IntNode, Exyaml.SetNode, Exyaml.OmapNode]
  ]

  # アトムに変換しないキー
  #
  # YAMLの値として読み込まれるアトムと同じになると、「.nan」と「nan」のように別のキーを
  # 区別できず、値が失われることがある。「__struct__」は、マップが構造体として扱われてしまう
  @no_atom_keys ["true", "false", "nil", "nan", "+inf", "-inf", "__struct__"]

  # 未処理で残っている末尾の数文字を、yamerlに処理させるための改行
  @flush "\n\n\n\n"

  # 同じ目的で、行を終わらせない場合に使う空白
  @spaces "    "

  # アンカーと、その後のタグと空白、次の文字
  # 次の文字は、「{」か「[」か、値が空のときに続きうる文字（行の終わり、「#」「,」「:」など）だけ
  # 長い行でも時間がかからないように、一致しなかった部分を何度も調べない書き方にする
  # 引用符の中の「&」に続けて本当のアンカーがあることもあるため、間の部分は先読みにする
  @re_anchor ~r/&[^\s,\[\]{}]*+(?=((?:[ \t]++!(?:<[^>\s]*+>|[^\s,\[\]{}]*+))?+[ \t]*+)([\[{\]},:#\r\n])?)/

  # 空白や「,」「[」「]」「{」「}」で区切られた、1続きの文字列
  # 長い行でも時間がかからないように、途中からは一致しないようにする
  @re_word ~r/(?<![^\s,\[\]{}])[^\s,\[\]{}]++/

  # 行の始めにある「!<…>」。「,」などを含むこともある
  @re_leading_verbatim_tag ~r/^[ \t]*+!<[^>\s]*+>/

  # 行の始めにタグやアンカーがあれば、それらの後に、コメント以外の何かが続く行
  @re_leading_node ~r/^[ \t]*+(?:(?:&[^\s,\[\]{}]*+|!(?:<[^>\s]*+>|[^\s,\[\]{}]*+))[ \t]*+)*+[^\s#]/

  # エイリアスのキーで始まる行
  @re_leading_alias_key ~r/^[ \t]*+\*[^\s,\[\]{}]++[ \t]*+:(?!\S)/

  # 空白だけの行と、コメントだけの行の、始まりの空白。入力の先頭には、BOMがあってもよい
  # 長い行でも時間がかからないように、行全体が正しい文字列かを調べるuを付けず、BOMはバイトで書く
  @re_blank_indent ~r/^(?:\xEF\xBB\xBF)?+[ \t]++(?=[#\r\n]|\z)/

  # 行の始めの、空白と「- 」「? 」「: 」の並びにある、最初のタブの前と、タブから後ろの空白、次の文字
  # 「:a」のような文字列と区別するため、「:」の後に空白以外の文字があれば、2文字にする
  @re_tab_separator ~r/^((?:\xEF\xBB\xBF)?+ *+(?:[-?:] ++)*+[-?:]?+)(\t[ \t]*+)(:\S|\S|)/

  # ディレクティブの名前。入力の先頭には、BOMがあってもよい
  @re_directive_name ~r/^\x{FEFF}?+%\K[^ \t\r\n]++/u

  # move_anchor/2で、アンカーの行番号に掛ける数。10億行までは、必ず1より小さくなる
  @anchor_line_scale 1.0e-9

  # 「!」「,」か入力の始めから4文字先までと、そのほか（feed_tags/3）
  # yamerl 0.10.0は、数文字先まで与えたときに「!」を処理する。前の行の「!」が残っていることもある
  @re_tag_piece ~r/((?:\A|[!,])(?:[^!,]{0,3}[!,])*+.{0,4})|[^!,]+/su

  # 「, :x」のように、「,」か入力の始めの後にある、空白でない文字が続く「:」と、その後の3文字まで
  # （feed_colons/3）。yamerl 0.10.0は、3文字先まで与えたときに「,」を処理する
  # 「\s」は全角空白などにも一致するため、使わない
  @re_colon_after_comma ~r/(?:\A|,)[ \t]*+:(?=([^ \t\r\n,\[\]{}].{0,2}))/su

  # フロー形式で、マップのキーか値の印になりうる「?」と「:」のうち、「,」の有無を調べるもの（mark_signs/3）
  # 行の途中の「:」は、直前に「,」があるものだけ
  @re_sign ~r/(?:^|,)(?:[ \t]|\xEF\xBB\xBF)*+\K:|\?(?=[\s,\[\]{}]|\z)/

  # 「?」か「:」の直前の、「,」か行の始め。間にアンカーやタグ、BOMがあるのは不正だが、「,」はある（mark_signs/3）
  # 「"x, &y" ?」のような引用符の中を、アンカーとみなさないように、引用符を除く
  @re_before_sign ~r/(\A|,)(?:[ \t]|\xEF\xBB\xBF|(?:!<[^>\s]*+>|[&!][^\s,\[\]{}"']*+)[ \t])*+\z/

  # 「-l: 1」のように、「-」で始まるが、リストの要素ではない行
  @re_dash_text ~r/^( *+)-[^\s]/

  # 行の始めか空白の後にあり、直後に括弧か「,」がある「:」（replace_colons/2）
  @re_colon_text ~r/(?:^(?:\xEF\xBB\xBF)?+|(?<=[ \t]))\K:(?=[\[\]{},])/

  # そのうち、フロー形式のキーの直後にあるもの。間に、値のタグやアンカーがあることもある
  @re_flow_key_text ~r/[\]}][ \t]*+:[ \t]++(?:[&!]\S*+[ \t]++)*+\K:(?=[\[\]{},])/

  # 引用符のない文字列の、その行での終わり。「:」なら、キーになる
  @re_plain_end ~r/:(?:\s|$)|\s#/

  # 同じ深さにあっても、マップのふつうのキーで始まらない行
  @re_not_key ~r/^ *+(?:[-?:]?\s|#|[-?:]?$)/

  # ディレクティブのトークン
  @directive_tokens [
    :yamerl_yaml_directive,
    :yamerl_tag_directive,
    :yamerl_reserved_directive
  ]

  # %TAGの定義のうち、使う文字数
  #
  # エラーメッセージなどが長くならないようにする。Exyamlが対応するタグは、どれもこれより短いため、
  # 切り詰めても、対応していないタグが、対応するタグに変わることはない
  @tag_prefix_limit 100

  # 長い数字を、少しずつ読ませるための区切り。最後の端数も分けて、数字の終わりで必ず調べる
  @re_long_digits ~r/[0-9]{101}|(?<=[0-9]{101})[0-9]++/

  # Unicodeにない文字と、上位サロゲートがない下位サロゲートの、エスケープの可能性があるもの
  # 引用符の中かどうかは分からないので、読ませて確かめる（find_bad_escape/4）
  @re_bad_escape ~r/
    (?:\\\\|\\(?:u|U0000)[dD][89abAB][0-9a-fA-F]{2}\\(?:u|U0000)[dD][c-fC-F])(*SKIP)(*FAIL)|
    \\(?:u|U0000)[dD][c-fC-F][0-9a-fA-F]{2}|
    \\U(?!000|0010)[0-9a-fA-F]{8}
  /x

  # その最短の長さ。「\uDC00」など
  @bad_escape_size 6

  # %YAMLの版と、「|」や「>」の後の字下げの数は、100桁まで。正しい入力では、どちらもずっと小さい
  # 区切る位置によって結果が変わらないように、@re_long_digitsの桁数と合わせる
  @header_number_limit 10 ** 100

  @version_message "Unsupported YAML version"
  @directive_message ~s(Missing "..." before a directive)

  # 前に「...」がないディレクティブで起きる、ほかのエラー（explain_directive/2）
  @directive_errors [
    :expected_sequence_entry_or_mapping_key_not_found,
    :unexpected_token,
    :invalid_block_scalar_indentation,
    # リストの後の、キーに見える「%TAG !e! tag:e:」
    :not_a_sequence
  ]

  # yamerl 0.10.0が、不正な値でエラーを返さずに例外になることがあるタグ。例外が起きるモジュールと、
  # 表示するエラーメッセージ
  @invalid_values %{
    ~c"tag:yaml.org,2002:bool" => {:yamerl_node_bool, "Invalid boolean"},
    ~c"tag:yaml.org,2002:null" => {:yamerl_node_null, "Invalid null"},
    ~c"tag:yaml.org,2002:float" => {:yamerl_node_float, "Invalid float"}
  }

  # 文字列の中で見つかるyamerlのエラーのうち、誤りのある場所が分かるもの（error_position/1）
  # サロゲートの誤りは、move_surrogate_error/3で位置を直す
  @errors_in_text [:invalid_block_scalar_header, :invalid_block_scalar_indentation]

  # 「:」で始まる行
  @re_value_line ~r/^ *+:(?:\s|$)/

  # 複数行にわたるキーに対する、yamerl 0.10.0の警告
  @multi_line_key_warning ~c"An implicit key must not span several lines"

  @nested_key_message ~s(Unsupported or wrongly indented "? " after another "? ")
  @empty_nested_key_message ~s(Unsupported ":" directly after "? ")

  # エイリアスで複製できる値の数。すべてのドキュメントの合計で、1バイト読むごとに1つ増やす
  #
  # 結果では、エイリアスごとに値が複製される。エイリアスを含む値を何段も参照すると、
  # 小さな入力でも、値の数が段ごとに何倍にもなる
  @copy_limit 1_000_000

  # 文字列、バイナリ、整数は、この大きさ（文字数かバイト数）ごとに、1つ多く数える
  @size_per_value 64

  #
  # 単一のYAMLドキュメントをロードする
  # 複数ドキュメントの場合はエラーとなる
  #
  @spec load(IO.device(), source(), keys()) :: Exyaml.value()
  def load(device, source, keys) do
    load_documents(device, source, keys)
    # 入力は、ここまでに最後まで読み終わっている
    # 複数ドキュメントかどうかチェックするため最大2つ取り出す
    |> Enum.take(2)
    |> case do
      [] -> nil
      [data] -> data
      _ -> raise Exyaml.DocumentError, message: "found multiple document"
    end
  end

  #
  # 複数のYAMLドキュメントを、入力の最後までロードして、リストで返す
  #
  @spec load_all(IO.device(), source(), keys()) :: [Exyaml.value()]
  def load_all(device, source, keys), do: load_documents(device, source, keys)

  defp load_documents(device, source, keys) do
    Stream.resource(
      fn -> stream_start(device, source) end,
      &stream_next/1,
      &stream_after/1
    )
    |> Enum.map(fn {{:yamerl_doc, node}, chunks} ->
      try do
        node_to_term(node, keys)
      catch
        {:bad_escape, start} -> chunks |> bad_escape_position(start) |> raise_escape_error()
      end
    end)
  end

  defp stream_start(io_device, source),
    do: {io_device, new_parser(source, @copy_limit, 1, nil), 1}

  # copiesは、エイリアスで複製できる値の数の残り
  # lineは、パーサーに最初に渡す行の、入力の先頭から数えた行番号
  # directivesは、このパーサーで読むドキュメントのディレクティブ（add_directive/2）
  defp new_parser(source, copies, line, directives) do
    parser = :yamerl_constr.new(source, directive_options(directives) ++ @parser_options)

    state = %{
      names: %{},
      copies: copies,
      flows: [],
      prev: nil,
      last: nil,
      tab: nil,
      colons: %{},
      signs: %{},
      directives: nil
    }

    # パーサーがトークンを渡す関数
    token_fun = parser |> yamerl_parser(:token_fun) |> number_anchors(state)
    yamerl_parser(parser, line: line, token_fun: token_fun)
  end

  # ディレクティブを、yamerlの設定に変える
  #
  # 版が1.xなら、今までどおり、指定がない場合と同じように読む。%YAML 1.1をyamerlに渡すと、
  # 数値や真偽値が、対応していない別の種類になる
  defp directive_options(nil), do: []

  defp directive_options(%{unsupported_version: {line, col}}),
    do: raise(Exyaml.ParseError, message: @version_message, line: line, col: col)

  defp directive_options(%{tags: tags}), do: [default_tags: Map.to_list(tags)]

  # 同じ名前の%TAGや、複数の%YAMLがあれば、yamerlと同じように、最後のものを使う
  # unsupported_versionは、対応していない版を指定する%YAMLの位置
  defp add_directive(token, nil),
    do: add_directive(token, %{tags: %{}, unsupported_version: nil})

  defp add_directive({:yamerl_tag_directive, _line, _col, handle, prefix}, directives),
    do: put_in(directives.tags[handle], shorten_prefix(prefix))

  defp add_directive({:yamerl_yaml_directive, line, col, {major, _minor}}, directives),
    do: %{directives | unsupported_version: if(major != 1, do: {line, col})}

  defp add_directive(_unknown, directives), do: directives

  defp shorten_prefix(prefix) do
    case Enum.split(prefix, @tag_prefix_limit) do
      {prefix, []} -> prefix
      {start, _rest} -> start ++ ~c"..."
    end
  end

  #
  # アンカーの名前に番号を付けて、同じ名前のアンカーを区別し、複製する値の数を数える
  #
  # yamerl 0.10.0は、コレクションが終わったときにアンカーを登録するため、「&x [&x 1]」では、
  # 後にある内側のアンカーが、外側のもので上書きされる
  #
  # 入れ子になった「? 」のキーも、ここでエラーにする（check_nested_key/2）
  #
  # namesは、名前ごとの、最後のアンカーの番号。copiesは、エイリアスで複製できる値の数の残り
  # flowsは、「{」や「[」ごとの、キーと値の印の状態。内側から順に並ぶ（track_flow/2）
  # lastは、アンカーを除く直前のトークンが、エイリアスなら{:alias, 名前}、ほかの値の終わりなら
  # :value（check_adjacent_value/2）
  # tabは、空白に置き換えたタブの後の、値の位置とタブの列（replace_separator/3）
  # colonsは、「:」を別の文字に置き換えた、文字列の始まりの位置（replace_colons/2）
  # signsは、「?」と「:」の位置ごとの、直前に「,」があるかどうか（mark_signs/3）
  # directivesは、ディレクティブがあれば、その内容（add_directive/2）
  # prevは、アンカーを除く直前のトークンが次のどれかなら、その種類と位置
  #
  #   :key         マップのキーの印
  #   :empty_key   キーの印と同じ位置に補われた、空のキー
  #   :value       マップの値の印
  #   :inner_value 「? 」と同じ行で、補われた空のキーの後にある、マップの値の印
  #   :inner_empty :inner_valueの印と同じ位置に補われた、空の値
  #
  defp number_anchors(fun, state) do
    fn
      # 入力の大きさに応じて、複製できる数を増やす
      {:add_copies, count} ->
        number_anchors(fun, %{state | copies: state.copies + count})

      {:tab, line, col, tab_col} ->
        number_anchors(fun, %{state | tab: {line, col, tab_col}})

      {:colon, position} ->
        number_anchors(fun, %{state | colons: Map.put(state.colons, position, true)})

      {:signs, signs} ->
        number_anchors(fun, %{state | signs: Map.merge(state.signs, signs)})

      {:yamerl_anchor, line, col, name} ->
        names = Map.update(state.names, name, 1, &(&1 + 1))
        token = {:yamerl_anchor, line, col, {name, names[name]}}
        # 値の印と、内側のマップの始まりの間にあることもある
        # アンカーの付いた空のキーは、補われたものではない
        prev =
          if match?({kind, _, _} when kind in [:value, :inner_value], state.prev), do: state.prev

        pass_token(fun, token, %{state | names: names, prev: prev})

      {:yamerl_alias, line, col, name} = token ->
        check_nested_key(token, state.prev)
        numbered = {name, state.names[name]}
        last = state.last
        state = %{state | prev: nil, last: {:alias, name}}

        # 登録済みのアンカーの値。まだ終わっていないコレクションは含まれない
        anchors = :get_constr |> fun.() |> yamerl_constr(:anchors)

        case :dict.find(numbered, anchors) do
          {:ok, node} ->
            check_adjacent_value(token, last)
            copies = subtract_values(node, state.copies)

            if copies < 0,
              do:
                raise(Exyaml.ParseError,
                  message: "Too many values copied by aliases",
                  line: line,
                  col: col
                )

            token = {:yamerl_alias, line, col, numbered}

            # アンカーはあるので、失敗するのは、エイリアスを置けない位置にある場合
            message = "Unexpected alias \"#{name}\""
            pass_alias(fun, token, %{state | copies: copies}, message, :unexpected_alias)

          # 元の名前のまま渡して、yamerlのエラーにする
          :error ->
            pass_alias(fun, token, state, unknown_alias(name), :unknown_alias)
        end

      token when elem(token, 0) in @directive_tokens ->
        # yamerlは、ディレクティブでは状態を変えないため、新しい関数を返さない
        :ok = fun.(token)
        {:ok, number_anchors(fun, %{state | directives: add_directive(token, state.directives)})}

      # 「---」の行ではパーサーを作り直すので、ディレクティブの後に「---」がない場合だけ
      #
      # YAMLとして不正。%YAML 1.1があると、yamerlは数値や真偽値を、対応していない別の種類にする
      {:yamerl_doc_start, line, col, _version, _tags} when state.directives != nil ->
        raise Exyaml.ParseError,
          message: ~s(Missing "---" after a directive),
          line: line,
          col: col

      # 「[? a]」のように、値の印がないキーの後で終わるマップ。「{? a}」と同じように、空の値を補う
      # yamerl 0.10.0は、「[」の中では補わないため、マップとして不正になる
      {:yamerl_collection_end, line, col, :flow, :mapping} = token
      when hd(state.flows) == :key ->
        empty_tag = {:yamerl_tag, line, col, {:non_specific, ~c"?"}}
        {:ok, fun} = number_anchors(fun, state).({:yamerl_mapping_value, line, col})
        {:ok, fun} = fun.({:yamerl_scalar, line, col, empty_tag, :flow, :plain, []})
        fun.(token)

      token when is_tuple(token) ->
        # フロー形式のコレクションの中には「...」を書けないので、要素として読む
        token = restore_colon(token, state.colons)
        if state.flows == [], do: check_misplaced_directive(token)
        check_tab_indent(token, state.tab)
        check_nested_key(token, state.prev)
        check_adjacent_value(token, state.last)
        check_comma(token, state)

        state = %{
          state
          | prev: position(token, state),
            last: if(value_end?(token), do: :value),
            flows: track_flow(token, state.flows)
        }

        pass_token(fun, token, state)

      # 入力の終わり。結果のリストの先頭に、次のパーサーに引き継ぐものを加える
      :get_docs ->
        [{state.copies, state.directives} | fun.(:get_docs)]

      :get_flows ->
        state.flows

      # 状態の取り出し
      request ->
        fun.(request)
    end
  end

  #
  # フロー形式のマップで、2つ目からのキーの前に「,」がなければ、エラーにする
  #
  # yamerl 0.10.0は、値の後に「:」や「? 」があると、「,」がなくても、次のキーの始まりとみなす
  # 「{a: 1 b: 2}」の「1 b」は、仕様どおり1つの文字列で、その後の「:」が不正になる
  #
  defp check_comma({:yamerl_mapping_key, line, col}, %{flows: [kind | _], signs: signs})
       when kind != nil do
    # 「a: 1」のように「? 」がないキーの位置は、記録にない
    with %{{^line, ^col} => {sign, false}} <- signs, do: raise_missing_comma(sign, line, col)
  end

  # キーの印と同じ位置にある値の印は、空のキーの後の「:」
  defp check_comma(
         {:yamerl_mapping_value, line, col},
         %{flows: [:invalid | _], prev: {_kind, line, col}, signs: signs}
       ) do
    if not match?(%{{^line, ^col} => {_sign, true}}, signs),
      do: raise_missing_comma(":", line, col)
  end

  defp check_comma(_token, _state), do: :ok

  defp raise_missing_comma(sign, line, col) do
    raise Exyaml.ParseError,
      message: missing_comma_message(sign),
      line: line,
      col: col
  end

  defp missing_comma_message(sign), do: ~s(Unexpected "#{sign}", a "," may be missing)

  # 行の中の「?」と「:」の直前に「,」があるかどうかを、パーサーに記録する
  # トークンには、「,」があったことが残らないため
  defp mark_signs(parser, data, line) do
    # 時間がかからないように、ありうる行だけを調べる
    sign? = String.contains?(data, ["?", ",:", " :", "\t:", "\uFEFF:"]) or match?(":" <> _, data)

    signs =
      if sign? and maybe_flow?(parser, data),
        do: Regex.scan(@re_sign, data, return: :index),
        else: []

    if signs != [] do
      # yamerlは、入力の始めのBOMだけは、桁に数えない
      start? = yamerl_parser(parser, :chars_idx) == 0 and unread_chars(parser) == []
      col = if start? and String.starts_with?(data, "\uFEFF"), do: 0, else: 1

      # 長い行でも時間がかからないように、桁は、前の印の位置から数える
      {signs, _last} =
        Enum.map_reduce(signs, {0, col}, fn [{pos, 1}], {start, col} ->
          before = binary_part(data, start, pos - start)
          col = col + length(String.to_charlist(before))

          comma? =
            case Regex.run(@re_before_sign, before) do
              [_all, ","] -> true
              [_all, ""] -> comma_pending?(parser)
              nil -> false
            end

          {{{line, col}, {binary_part(data, pos, 1), comma?}}, {pos, col}}
        end)

      token_fun = yamerl_parser(parser, :token_fun)
      yamerl_parser(parser, token_fun: token_fun.({:signs, Map.new(signs)}))
    else
      parser
    end
  end

  # yamerlは末尾の数文字を処理せずに待つことがあるため、前の行の「{」や「[」がまだ残っていることがある
  # 入力の最初の数バイトは、文字コードを調べるために、文字にする前の形で残っている
  defp maybe_flow?(parser, data) do
    in_flow_collection?(parser) or String.contains?(data, ["{", "["]) or
      Enum.any?(unread_chars(parser), &(&1 in ~c"{["))
  end

  # 前の行までの最後が「,」か、「{」や「[」かどうか。その後のアンカーやタグは飛ばす
  defp comma_pending?(parser) do
    parser = feed_spaces(parser)

    entry_expected?(parser) or
      (yamerl_parser(parser, :waiting_for_kvpair) and
         elem(newest_token(parser), 0) in [:yamerl_anchor, :yamerl_tag])
  rescue
    # 本来の処理の結果に任せる
    _error -> true
  catch
    {:yamerl_exception, _errors} -> true
  end

  # replace_colons/2で置き換えた「:」を元に戻す
  defp restore_colon({:yamerl_scalar, line, col, tag, :flow, :plain, [_x | text]} = token, colons) do
    if is_map_key(colons, {line, col}),
      do: {:yamerl_scalar, line, col, tag, :flow, :plain, [?: | text]},
      else: token
  end

  defp restore_colon(token, _colons), do: token

  #
  # 前に「...」がないディレクティブをエラーにする
  #
  # yamerl 0.10.0は、文書の途中では「%」を引用符のない文字列の始まりとして受け入れるため、
  # 「%TAG !! tag:x:」などがキーになる
  #
  # YAMLでは、「%」で始まる文字列はどれも引用符が必要だが、「a: %d」などは今までどおり読む
  # 0.2.1までのExyamlは、引用符を付けずに書き出していた
  #
  defp check_misplaced_directive({:yamerl_scalar, line, 1, _tag, _style, :plain, [?% | name]}) do
    with [char | _rest] when char in ~c" \t" <- directive_rest(name),
         do: throw_yamerl_error(@directive_message, line, 1, :directive)
  end

  defp check_misplaced_directive(_token), do: :ok

  defp directive_rest(~c"TAG" ++ rest), do: rest
  defp directive_rest(~c"YAML" ++ rest), do: rest
  defp directive_rest(_name), do: nil

  #
  # ディレクティブに見える行の番号をすべて、yamerlが使わない設定として、パーサーに残す
  #
  # 「a: 1」の次の行の「%YAML 1.2」などは、文字列として渡される前に、yamerlがエラーにする
  # そのエラーには行の内容がなく、後の行を読むまで見つからないこともある（explain_directive/2）
  # 続いたディレクティブは、1つの文字列とみなされて、最初の行でエラーになる
  #
  defp save_directive_line(parser, <<"%TAG", char, _rest::binary>>, line) when char in ~c" \t",
    do: save_option(parser, :directive_lines, [line | directive_lines(parser)])

  defp save_directive_line(parser, <<"%YAML", char, _rest::binary>>, line) when char in ~c" \t",
    do: save_option(parser, :directive_lines, [line | directive_lines(parser)])

  defp save_directive_line(parser, _data, _line), do: parser

  defp directive_lines(parser), do: saved_option(parser, :directive_lines) || []

  # 前に「...」がないディレクティブが原因のエラーなら、そのことを示すエラーにする
  defp explain_directive({_, _, _, _, _, name, _, extra} = error, parser)
       when name in @directive_errors do
    {line, col} = error_position(error)

    if col == 1 and line in directive_lines(parser) and not in_flow_collection?(parser),
      do:
        {:yamerl_parsing_error, :error, @directive_message, line, col, :directive, :undefined,
         extra},
      else: error
  end

  defp explain_directive(error, _parser), do: error

  # タブの後が、「- 」や「? 」か、「'a': 1」のようなキーなら、タブで字下げしたコレクションになる
  defp check_tab_indent(
         {:yamerl_collection_start, line, col, _, :block, _},
         {line, col, tab_col}
       ),
       do: raise_tab_error(line, tab_col)

  defp check_tab_indent(_token, _tab), do: :ok

  defp raise_tab_error(line, col),
    do: raise(Exyaml.ParseError, message: "Tab in the indentation", line: line, col: col)

  # 状態が変わると、次のトークンを受け取る関数が返る
  defp pass_token(fun, token, state) do
    case fun.(token) do
      {:ok, fun} -> {:ok, number_anchors(fun, state)}
      :ok -> :ok
    end
  rescue
    error in [ArgumentError, FunctionClauseError] ->
      case token_error(token, error, __STACKTRACE__) do
        {message, line, col} -> throw_yamerl_error(message, line, col, :crash)
        nil -> reraise error, __STACKTRACE__
      end
  end

  # yamerlにトークンを渡すと例外になった場合の、エラーメッセージと位置。分からなければnil
  defp token_error({:yamerl_scalar, line, col, tag, _, _, _}, _error, stacktrace),
    do: value_error(tag, line, col, stacktrace)

  defp token_error({:yamerl_collection_start, line, col, tag, _, _}, _error, stacktrace),
    do: value_error(tag, line, col, stacktrace)

  # 別の値のすぐ後にある、アンカーのないエイリアス。ArgumentErrorは、pass_alias/5で処理する
  defp token_error({:yamerl_alias, line, col, name}, %FunctionClauseError{}, _stacktrace)
       when is_list(name),
       do: {unknown_alias(name), line, col}

  defp token_error(_token, _error, _stacktrace), do: nil

  # 値を囲むコレクションの処理で例外になることもあるので、例外が起きたモジュールを確かめる
  defp value_error({:yamerl_tag, _line, _col, uri}, line, col, stacktrace) do
    with %{^uri => {module, message}} <- @invalid_values,
         true <- Enum.any?(stacktrace, &(elem(&1, 0) == module)) do
      {message, line, col}
    else
      _ -> nil
    end
  end

  # yamerl 0.10.0は、名前に番号が付いているか、Latin-1にない文字があると、エラーメッセージを作れない
  defp pass_alias(fun, {:yamerl_alias, line, col, _name} = token, state, message, error_name) do
    pass_token(fun, token, state)
  rescue
    ArgumentError -> throw_yamerl_error(message, line, col, error_name)
  end

  defp unknown_alias(name), do: "No anchor corresponds to alias \"#{name}\""

  #
  # エイリアスの前後に、「,」などの区切りなしで別の値が並んでいたら、エラーにする
  #
  # yamerl 0.10.0は、エイリアス以外の値だけを調べるため、「[*x *x]」などでは値が1つ消える
  #
  # 閉じていない「{」の最後にあるエイリアスは、間に「,」があっても、ここに来る
  defp check_adjacent_value({:yamerl_alias, line, col, name}, last) when last != nil,
    do: throw_yamerl_error("Unexpected alias \"#{name}\"", line, col, :unexpected_alias)

  defp check_adjacent_value(token, {:alias, name})
       when elem(token, 0) in [:yamerl_scalar, :yamerl_collection_start] do
    raise Exyaml.ParseError,
      message: "Unexpected value after alias \"#{name}\"",
      line: elem(token, 1),
      col: elem(token, 2)
  end

  defp check_adjacent_value(_token, _last), do: :ok

  defp value_end?(token), do: elem(token, 0) in [:yamerl_scalar, :yamerl_collection_end]

  # フロー形式の「[? : 1]」なら正しい。「? 」のない空のキーは、「:」と同じ位置になる
  defp position(
         {:yamerl_mapping_value, line, col},
         %{prev: {:empty_key, line, key_col}, flows: []}
       )
       when col > key_col,
       do: {:inner_value, line, col}

  defp position({:yamerl_mapping_value, line, col}, _state), do: {:value, line, col}
  defp position({:yamerl_mapping_key, line, col}, _state), do: {:key, line, col}

  # タグの付いた空のキーや値は、補われたものではない。「!」だけのタグは{:non_specific, ~c"!"}になる
  defp position(
         {:yamerl_scalar, line, col, {:yamerl_tag, _, _, {:non_specific, ~c"?"}}, _, :plain, []},
         %{prev: {kind, line, col}}
       )
       when kind in [:key, :inner_value],
       do: {if(kind == :key, do: :empty_key, else: :inner_empty), line, col}

  defp position(_token, _state), do: nil

  #
  # 「{」や「[」ごとに、キーと値の印の状態を記録する
  #
  #   nil      キーも値の印もまだない
  #   :key     キーの後に、値の印がまだない
  #   :value   値の印がある
  #   :invalid 「[? ? a]」や「[a: ? b]」のように、カンマを挟まずに、次のキーがある。
  #            空の値を補わずに、エラーにする。「{」のマップの2つ目からのキーもこの状態になるが、
  #            空の値はyamerlが補うので、影響しない
  #
  defp track_flow({:yamerl_collection_start, _line, _col, _tag, :flow, _kind}, flows),
    do: [nil | flows]

  defp track_flow({:yamerl_collection_end, _line, _col, :flow, _kind}, [_ | flows]), do: flows
  defp track_flow({:yamerl_mapping_key, _line, _col}, [nil | flows]), do: [:key | flows]
  defp track_flow({:yamerl_mapping_key, _line, _col}, [_ | flows]), do: [:invalid | flows]
  defp track_flow({:yamerl_mapping_value, _line, _col}, [:key | flows]), do: [:value | flows]
  defp track_flow(_token, flows), do: flows

  #
  # 「? 」の直後にあるブロック形式のマップが、「? 」か空のキーで始まるなら、エラーにする
  #
  # yamerl 0.10.0は、内側の「? 」の前に値の印を補い、内側のマップを、キーではなく値として扱う
  # 補った印は、内側のマップの始まりと同じ位置になる。本物の「:」なら、同じ位置にはならない
  # 「? [a]」の次の行の「? 」を深く字下げした場合のように、不正なYAMLが当てはまることもある
  #
  defp check_nested_key(
         {:yamerl_collection_start, line, col, _tag, :block, :mapping},
         {kind, line, col}
       )
       when kind in [:value, :inner_value],
       do: raise(Exyaml.ParseError, message: @nested_key_message, line: line, col: col)

  # 「? : 1」の「:」は、内側のマップの値の印だが、yamerl 0.10.0は、外側のマップのものとして扱う
  # 入力が「? 」で終わる場合も、終わりの位置に値の印が補われる。そのときだけ、印がマップの
  # 終わりより前にない
  defp check_nested_key({:yamerl_scalar, line, col, _, _, _, []}, {:inner_value, line, col}),
    do: :ok

  defp check_nested_key(
         {:yamerl_collection_end, end_line, end_col, :block, :mapping},
         {:inner_empty, line, col}
       )
       when {end_line, end_col} <= {line, col},
       do: :ok

  defp check_nested_key(_token, {kind, line, col}) when kind in [:inner_value, :inner_empty],
    do: raise(Exyaml.ParseError, message: @empty_nested_key_message, line: line, col: col)

  defp check_nested_key(_token, _prev), do: :ok

  defp add_copies(parser, count) do
    token_fun = yamerl_parser(parser, :token_fun)
    yamerl_parser(parser, token_fun: token_fun.({:add_copies, count}))
  end

  # 値の数を、copiesから引く。負になったら、残りは数えない
  defp subtract_values(_node, copies) when copies < 0, do: copies

  defp subtract_values({:yamerl_str, _mod, _tag, _pos, str}, copies),
    do: copies - 1 - div(length(str), @size_per_value)

  defp subtract_values({:yamerl_binary, _mod, _tag, _pos, bin}, copies),
    do: copies - 1 - div(byte_size(bin), @size_per_value)

  defp subtract_values({:yamerl_int, _mod, _tag, _pos, int}, copies),
    do: copies - 1 - div(:erlang.external_size(int), @size_per_value)

  defp subtract_values({:yamerl_seq, _mod, _tag, _pos, seq, _count}, copies),
    do: Enum.reduce(seq, copies - 1, &subtract_values/2)

  defp subtract_values({:exyaml_set, _mod, _tag, _pos, items}, copies),
    do: Enum.reduce(items, copies - 1, &subtract_values/2)

  defp subtract_values({type, _mod, _tag, _pos, pairs}, copies)
       when type in [:yamerl_map, :exyaml_omap] do
    Enum.reduce(pairs, copies - 1, fn {key, val}, copies ->
      subtract_values(val, subtract_values(key, copies))
    end)
  end

  defp subtract_values(_scalar, copies), do: copies - 1

  # 入力が終わると、パーサーの代わりに、次のパーサーに引き継ぐものが入る
  defp stream_next({_io_device, {_copies, _directives}, _line}), do: {:halt, :ok}

  defp stream_next({io_device, parser, line}) do
    {doc, parser} =
      case IO.read(io_device, :line) do
        # デバイスの文字コードとして不正なバイト列が含まれていた場合
        {:error, {:no_translation, _from, _to}} ->
          raise Exyaml.ParseError, message: "Invalid UTF-8 encoding", line: line

        data ->
          do_stream(data, parser, line)
      end

    {doc, {io_device, parser, line + 1}}
  end

  defp stream_after(:ok), do: :ok
  # stream_next 処理中に例外が発生たい場合、この節が呼び出される
  defp stream_after(_), do: :error
  #
  # 読み込んだ文字列データをパーサーに入力していく
  #
  defp do_stream({:error, reason}, _parser, _line), do: raise(IO.StreamError, reason: reason)
  defp do_stream(:eof, parser, _line), do: parser_next(parser, last_chunk(parser), nil)

  defp do_stream(data, parser, line) do
    # StringIOが返す行は、入力全体への参照になっている。そのまま使うと、入力が大きいときに、
    # 行の一部を使うだけでも大きなバイナリとみなされ、全メモリのGCが繰り返されるため、コピーして切り離す
    data = data |> to_string() |> :binary.copy()
    parser = parser |> add_copies(byte_size(data)) |> save_directive_line(data, line)
    data = replace_tabs(parser, data, line)
    {parser, data} = replace_separator(parser, data, line)
    data = rename_directive(parser, data)
    parser = mark_signs(parser, data, line)

    #
    # YAMLセパレータ毎に区切ってストリームの要素とする
    #
    cond do
      Regex.match?(@re_document_sep, data) ->
        # ディレクティブは、次の「---」のドキュメントだけに効く
        {doc, parser} = parser_restart(parser, "", line, true)
        parser = mark_signs(parser, data, line)
        {parser, data, _done?} = replace_colons(parser, data)
        feed_line(parser, data, doc)

      document_end?(parser, data) ->
        parser_restart(parser, data, line + 1, false)

      true ->
        # 時間がかからないように、ありうる行だけを調べる
        colon? = String.contains?(data, [":[", ":]", ":{", ":}", ":,"])

        {parser, data, done?} =
          if colon?, do: replace_colons(parser, data), else: {parser, data, true}

        key = required_key(parser, data)

        parser = parser |> close_list(data) |> close_pending_keys(data)

        # 行の前半で例外になるために、置き換えられなかったもの
        {parser, data, _done?} =
          if done?, do: {parser, data, true}, else: replace_colons(parser, data)

        if key && try_line(parser, data) == :crash, do: check_crashed_key(parser, data, key)

        {doc, parser} = feed_line(parser, data, [])

        if key, do: check_required_key(parser, key)
        {doc, parser}
    end
  end

  # コメント付きの「...」は、引用符の中では、今までどおり文字列の一部として読む
  # コメントに見える部分に閉じる引用符があると、エラーにならずに文書が分かれるため
  defp document_end?(parser, data) do
    Regex.match?(@re_document_end, data) or
      (Regex.match?(@re_document_end_comment, data) and
         parsing_state(parser, @spaces) != :quoted_text)
  end

  #
  # 前の行までに、後に「:」が必要な値があり、まだ「:」がなければ、その位置と階層の深さを返す
  #
  # 「a:」の次の行の「b」のように、キーと同じ深さにある値は、キーでなければならない
  # 「? 」のキーの後に、同じ深さの「:」で始まる行が続けば、字下げが足りなくても、キーとして
  # 読めるので、対象にしない
  #
  defp required_key(parser, data) do
    # 時間がかからないように、値がありうる場合だけを調べる
    # yamerlが処理せずに待っている末尾の数文字に、値があることもある
    # 「{」や「[」の中には、「:」が必要な値はない
    unread = unread_chars(parser)

    with true <- key_required?(parser) or Enum.any?(unread, &(&1 not in ~c" \t\r\n")),
         false <- inside_flow?(parser, unread),
         ended when is_tuple(ended) <- try_line(parser, ""),
         [impl_key(required: true, possible: true, line: line, col: col) | rest] <-
           yamerl_parser(ended, :ik_stack),
         false <-
           in_explicit_key?(ended) and indent_of(data) == col and
             Regex.match?(@re_value_line, data) do
      {line, col, length(rest)}
    else
      _ -> nil
    end
  end

  # 「? 」のキーがあり、その値の「:」がまだないかどうか
  defp in_explicit_key?(parser) do
    case get_parser_collection(parser) do
      bcoll(kind: :mapping, kidx: key, vidx: value) -> key > value
      _ -> false
    end
  end

  #
  # required_key/2の値が、次の行で別の値に置き換わっていれば、エラーにする
  #
  # yamerl 0.10.0は、「:」がないまま入力が終わればエラーにするが、次の行に別のキーがあると、
  # 確かめずに、前のキーの値とみなす。同じエラーにする
  #
  defp check_required_key(parser, key) do
    with ended when is_tuple(ended) <- try_line(parser, "") do
      # 「:」が見つかっていれば、複数行にわたるキーのエラーになる
      parser |> check_warnings(ended, "") |> raise_if_replaced(key)
    end
  end

  # 「? 」のキーの後に別のキーがあると、yamerlの中で例外になる。その直前のパーサーで調べる
  defp check_crashed_key(parser, data, {line, _col, _depth} = key) do
    last_parser =
      Enum.reduce_while(String.codepoints(data <> @flush), parser, fn char, parser ->
        case feed_char(parser, char) do
          {:ok, new_parser} -> {:cont, new_parser}
          :error -> {:halt, parser}
        end
      end)

    # 引用符の中の不正な文字など、値の行を処理しきる前の例外は、そのままにする
    if get_parser_pos(last_parser)[:line] > line, do: raise_if_replaced(last_parser, key)
  end

  defp raise_if_replaced(parser, {line, col, depth}) do
    # 値がまだ終わっていなければ、変わらない。次の行が「:」で始まれば、possibleがfalseになる
    key = parser |> yamerl_parser(:ik_stack) |> Enum.at(-depth - 1)

    if not match?(impl_key(possible: true, line: ^line, col: ^col), key) do
      message = "Expected sequence entry or mapping implicit key not found"
      name = :expected_sequence_entry_or_mapping_key_not_found

      {:yamerl_parsing_error, :error, message, line, col, name, :undefined, []}
      |> explain_directive(parser)
      |> raise_parse_error()
    end
  end

  #
  # 空白だけの行と、コメントだけの行の始まりにあるタブを、空白に置き換える
  #
  # yamerl 0.10.0は、キーを置ける位置では、行の始まりのタブを読み飛ばさず、文字列の始まりとみなす
  # 文字列の途中の行は変えない。「|」や「>」の文字列では、タブが内容になる
  # ただし、タブの前の空白が足りないと、yamerlはそこで文字列を終え、タブから別の文字列を始める
  # 誤った値になることがあり、YAMLとしても不正なので、エラーにする
  #
  defp replace_tabs(parser, data, line) do
    with [indent] <- Regex.run(@re_blank_indent, data),
         [spaces, _rest] <- String.split(indent, "\t", parts: 2) do
      # yamerlは末尾の数文字を処理せずに待つことがあるため、空白を補って処理させる
      case parsing_state(parser, @spaces) do
        :next_token ->
          String.replace(indent, "\t", " ") <> binary_slice(data, byte_size(indent)..-1//1)

        :block_text ->
          if parsing_state(parser, indent) != :block_text,
            do:
              raise(Exyaml.ParseError,
                message: "Tab in the indentation of block text",
                line: line,
                col: String.length(spaces) + 1
              )

          data

        _ ->
          data
      end
    else
      _ -> data
    end
  end

  #
  # 「:[a]」のように、「:」の直後に括弧か「,」がある引用符のない文字列の、始まりの「:」を、別の文字に
  # 置き換える。パーサーと、行の入力と、行の最後まで調べたかどうかを返す
  #
  # yamerl 0.10.0は、フロー形式の中でなくても、このような「:」をマップの値の印とみなす
  # 置き換えた位置をパーサーに記録し、値を作る前に元に戻す（restore_colon/2）
  #
  defp replace_colons(parser, data) do
    case colon_spots(@re_colon_text, data) do
      [] ->
        {parser, data, true}

      spots ->
        token_fun = yamerl_parser(parser, :token_fun)
        # 値を作らずに、行を試しに読ませる
        trial = yamerl_parser(parser, token_fun: &ignore_token(token_fun, &1))

        case replace_colons(spots, {trial, 0, parser, data}, false) do
          {_parser, ^data, true} -> {parser, data, true}
          result -> check_replaced(result, {trial, parser, data})
        end
    end
  end

  defp check_replaced({_parser, new_data, _done?} = result, {trial, parser, data}) do
    # 「? a」の次の行の「:{b: 1, c: 2}」のように、文字列としては不正な行は、今までどおり読む
    if new_data != data and try_line(trial, new_data) == :error and
         is_tuple(try_line(trial, data)),
       do: {parser, data, true},
       else: result
  end

  defp colon_spots(regex, data),
    do: for([{pos, 1}] <- Regex.scan(regex, data, return: :index), do: pos)

  # startは、試しに読ませた長さ。in_flow?は、フロー形式の中の位置を絞り込んだかどうか
  defp replace_colons([], {_trial, _start, parser, data}, _in_flow?), do: {parser, data, true}

  defp replace_colons([pos | spots], {trial, start, parser, data}, in_flow?) do
    {:continue, trial} = next_chunk(trial, binary_part(data, start, pos - start), false)
    rest = binary_slice(data, (pos + 1)..-1//1)

    case colon_position(trial, rest) do
      # 後に文字列があるのは、「[a, :[b]]: :[c]」のように、フロー形式のキーの直後だけ
      # 1度絞り込めば、その後は変わらない
      :flow when not in_flow? ->
        spots = for spot <- colon_spots(@re_flow_key_text, data), spot > pos, do: spot
        replace_colons(spots, {trial, pos, parser, data}, true)

      result when result in [:flow, nil] ->
        replace_colons(spots, {trial, pos, parser, data}, in_flow?)

      position ->
        token_fun = yamerl_parser(parser, :token_fun).({:colon, position})
        data = binary_part(data, 0, pos) <> "x" <> rest
        acc = {trial, pos, yamerl_parser(parser, token_fun: token_fun), data}
        replace_colons(spots, acc, in_flow?)
    end
  rescue
    # 本来の処理の結果に任せる
    _error -> {parser, data, false}
  catch
    {:yamerl_exception, _errors} -> {parser, data, false}
  end

  #
  # 次の「:」が、ブロック形式の中の、引用符のない文字列の始まりなら、その位置
  # フロー形式の中なら、:flow
  #
  # 「"a" :[b]」のように、同じ行の値の後にある「:」は、今までどおり、マップの値の印として読む
  # 「? a」の次の行の「:[b]」も同じ。キーが必要な位置なので、文字列ならエラーになる
  #
  defp colon_position(parser, rest) do
    # yamerlは末尾の数文字を処理せずに待つことがあるため、文字を補って処理させる
    filler = "xxxx"
    {:continue, fed} = next_chunk(parser, filler, false)
    [line: line, column: end_col] = get_parser_pos(fed)
    col = end_col - byte_size(filler)

    text? =
      Enum.any?(
        parser_env(fed),
        &match?({:flow_scalar_ctx, :plain, ^line, ^col, _, _, _, _, _, _}, &1)
      )

    with bcoll() <- get_parser_collection(fed),
         true <- text?,
         false <- value_before?(fed, line),
         true <- not key_required?(fed) or match?([":" <> _], Regex.run(@re_plain_end, rest)) do
      {line, col}
    else
      fcoll() -> :flow
      _ -> nil
    end
  end

  # 同じ行に、キーになれる値があるかどうか
  defp value_before?(yamerl_parser(last_token_endline: line) = parser, line) do
    case newest_token(parser) do
      # 「|」や「>」の文字列と、その後で終わるコレクションは、次の行で終わるとみなされる
      {:yamerl_scalar, _line, _col, _tag, :block, _style, _text} -> false
      {:yamerl_collection_end, _line, _col, :block, _kind} -> false
      {:yamerl_alias, _line, _col, _name} -> true
      token -> value_end?(token)
    end
  end

  defp value_before?(_parser, _line), do: false

  #
  # 「-」「?」「:」の後や、行の始めにあるタブを、空白に置き換える。パーサーと、行の入力を返す
  #
  # yamerl 0.10.0は、キーを置ける位置ではタブを読み飛ばさず、引用符のない文字列の始まりとみなす
  # そのため、後の「'a'」や「[a]」などが、文字列の一部になる
  #
  # YAMLでは、タブは値の前の空白にはなるが、字下げにはならない。タブの後にキーや「- 」などがあれば、
  # エラーにする（check_tab_indent/2）
  #
  defp replace_separator(parser, data, line) do
    with [found, before, tabs, next] <- Regex.run(@re_tab_separator, data),
         # 時間がかからないように、「[」や「{」の中なら、行を試しに読ませない
         false <- inside_flow?(parser, unread_chars(parser)),
         {:separator, col} <- tab_role(parser, before, next) do
      token_fun = yamerl_parser(parser, :token_fun)
      token_fun = token_fun.({:tab, line, col + byte_size(tabs), col})
      rest = binary_slice(data, byte_size(found)..-1//1)

      {yamerl_parser(parser, token_fun: token_fun),
       before <> String.duplicate(" ", byte_size(tabs)) <> next <> rest}
    else
      {:indentation, col} -> raise_tab_error(line, col)
      _ -> {parser, data}
    end
  end

  #
  # 行をbeforeまで入力した位置にあるタブの役割と、その列
  #
  #   :separator   値の前の空白
  #   :indentation 字下げ。囲むコレクションより深い空白がない場合
  #   :text        文字列の一部など、そのほか
  #
  defp tab_role(parser, before, next) do
    # yamerlは末尾の数文字を処理せずに待つことがあるため、空白を補って処理させる
    {:continue, fed_parser} = next_chunk(parser, before <> @spaces, false)
    yamerl_parser(line: line, cur_coll: coll) = fed_parser

    # 残っている文字は、すべて補った空白。yamerlは、入力の先頭のBOMだけを列に数えない
    [line: _line, column: end_col] = get_parser_pos(fed_parser)
    col = end_col + length(get_parser_chars(fed_parser)) - byte_size(@spaces)
    mark_col = col - 1

    cond do
      not match?(bcoll(), coll) ->
        :text

      # 文字列の途中などではなく、本当に「-」などの記号であることを確かめる
      String.ends_with?(before, ["-", "?", ":"]) ->
        cond do
          not match?({_name, ^line, ^mark_col}, newest_token(fed_parser)) -> :text
          next == ":" -> {:indentation, col}
          true -> {:separator, col}
        end

      parsing_state(parser, before <> @spaces) == :next_token ->
        # 「: 」は、空のキーで始まるマップになる。yamerl 0.10.0では、別のエラーになることもある
        if col > bcoll(coll, :indent) and next != ":",
          do: {:separator, col},
          else: {:indentation, col}

      # 文字列の後の、空白だけの行と、コメントだけの行では、タブを使える
      next not in ["", "#"] and ends_text?(parser, fed_parser, before) ->
        {:indentation, col}

      true ->
        :text
    end
  rescue
    # 本来の処理の結果に任せる
    _error -> :text
  catch
    {:yamerl_exception, _errors} -> :text
  end

  #
  # 前の行から続く、引用符のない文字列や、「|」や「>」の文字列が、indentで字下げした行で終わるかどうか
  #
  # 終わるなら、行の空白だけを入力したblank_parserにはない、それまでの文字列のトークンができる
  # 「!!binary」の途中など、それまでの文字列だけでは不正な値なら、終わったときに例外になる
  # yamerl 0.10.0は、タブも1文字分の字下げとして数えるため、行をそのまま渡すと、文字列が続くことがある
  #
  defp ends_text?(parser, blank_parser, indent) do
    {:continue, fed_parser} = next_chunk(parser, indent <> "x" <> @spaces, false)
    newest_token(fed_parser) != newest_token(blank_parser)
  rescue
    _error -> true
  catch
    {:yamerl_exception, _errors} -> true
  end

  # 最後のトークン。出力を待つトークンは、新しい順に並んでいる
  defp newest_token(yamerl_parser(tokens: queued, last_token: last)), do: List.first(queued, last)

  # dataを入力した後に、次のトークンを探しているか、「|」や「>」の文字列の途中か、
  # 引用符の中か、そのほかか
  # 文字列などの途中では、処理を続けるための関数が、無名関数の環境に入っている
  defp parsing_state(parser, data) do
    {:continue, parser} = next_chunk(parser, data, false)
    state = yamerl_parser(parser, :stream_state)
    {:env, env} = Function.info(state, :env)

    case for(fun <- [state | env], is_function(fun), do: Function.info(fun, :name)) do
      [{:name, :do_find_next_token}] -> :next_token
      [_, {:name, :do_parse_block_scalar}] -> :block_text
      [_, {:name, :do_parse_flow_scalar}] -> if quoted?(env), do: :quoted_text, else: :other
      _ -> :other
    end
  rescue
    # 本来の処理の結果に任せる
    _error -> :other
  catch
    {:yamerl_exception, _errors} -> :other
  end

  # 環境には、引用符の種類を最初の項目に持つ、文字列の状態も入っている
  defp quoted?(env) do
    Enum.any?(env, fn value ->
      Record.is_record(value, :flow_scalar_ctx) and
        elem(value, 1) in [:double_quoted, :single_quoted]
    end)
  end

  #
  # 未知のディレクティブの名前にある、Latin-1にない文字を置き換える
  #
  # 未知のディレクティブは無視されるが、yamerl 0.10.0は、その警告のメッセージを作れない
  # 文字列の途中の行やキーなどを変えないように、置き換えれば読める場合だけにする
  #
  defp rename_directive(parser, data) do
    renamed = Regex.replace(@re_directive_name, data, &String.replace(&1, ~r/[^\x00-\xFF]/u, "_"))

    if renamed != data and try_line(parser, data) == :crash and
         try_line(parser, renamed) != :crash,
       do: renamed,
       else: data
  end

  #
  # 1行をパーサーに入力する
  #
  # yamerl 0.10.0は、「&x {」や「&x [」のように同じ行にあるアンカーを、コレクションではなく、
  # その後の最初のスカラーに付ける。また、「a: &x」のように値が空なら、補った値の位置がアンカー
  # より前になるため、アンカーを空の値ではなく、その後のスカラーに付ける
  # アンカーが前の行にあれば正しいので、その後の文字の前まで処理したところで、行番号を小さくする
  #
  defp feed_line(parser, data, doc) do
    check_properties(parser, data)

    {parser, rest} =
      feed_anchors(parser, data, fn parser, data ->
        {[], parser} = parser_next(parser, data, [])
        parser
      end)

    parser_next(parser, rest, doc)
  end

  #
  # 値の後やエイリアスの前など、付ける値のない位置にタグやアンカーがあれば、エラーにする
  #
  # yamerl 0.10.0は、間に別の値や区切りがあっても、次に来た値に付ける
  # 試しに読ませて調べるので、元の処理には影響しない
  #
  defp check_properties(parser, data) do
    case find_misplaced(parser, data, property_spots(data)) do
      {message, token} ->
        {line, col} = token_position(token)
        raise Exyaml.ParseError, message: message, line: line, col: col

      nil ->
        :ok
    end
  end

  #
  # 時間がかからないように調べる、疑わしい位置。{位置, 順番, 種類, 行の始めにあるかどうか}
  #
  # 1続きの文字列には、最後にしかタグ、アンカー、エイリアスがないため、終わりの位置だけを調べる
  #
  defp property_spots(data) do
    if String.contains?(data, ["!", "&", "*"]) do
      indent = byte_size(data) - byte_size(String.trim_leading(data))
      verbatim? = String.contains?(data, "!<")

      # 「,」などを含む「!<…>」は、1続きの文字列にならない
      leading_stop =
        case Regex.run(@re_leading_verbatim_tag, data, return: :index) do
          [{0, length}] -> length
          nil -> nil
        end

      for [{pos, length}] <- Regex.scan(@re_word, data, return: :index),
          word = binary_part(data, pos, length),
          stop <- word_stops(data, pos, word, verbatim?),
          do: {stop, 0, :check, pos <= indent or stop == leading_stop}
    else
      []
    end
  end

  # 「!<…>」は、すぐ後に別の文字が続くこともある
  defp word_stops(data, pos, word, verbatim?) do
    tag_end = if verbatim?, do: :binary.match(word, ">"), else: :nomatch
    word_end = pos + byte_size(word)

    case tag_end do
      {offset, 1} -> Enum.uniq([pos + offset + 1, word_end])
      :nomatch -> if suspicious?(data, pos, word), do: [word_end], else: []
    end
  end

  # 「- 」や「,」などのすぐ後にあれば、必ず正しい位置なので、調べない
  defp suspicious?(data, pos, <<char, _rest::binary>>) when char in ~c"!&*",
    do: not after_indicator?(data, pos - 1)

  # 引用符で終わる値やキーのすぐ後にあることもある
  defp suspicious?(_data, _pos, word),
    do: String.contains?(word, ["\"", "'"]) and String.contains?(word, ["!", "&", "*"])

  defp after_indicator?(_data, -1), do: false

  defp after_indicator?(data, pos) do
    case :binary.at(data, pos) do
      char when char in ~c" \t" -> after_indicator?(data, pos - 1)
      char when char in ~c",[{" -> true
      char when char in ~c"-?" -> pos == 0 or :binary.at(data, pos - 1) in ~c" \t"
      # 「*x:」などの「:」は、名前の一部になる
      ?: -> word_start(data, pos) not in ~c"!&*"
      _ -> false
    end
  end

  # posを含む、1続きの文字列の最初の文字
  defp word_start(data, pos) do
    if pos == 0 or :binary.at(data, pos - 1) in ~c" \t,[]{}",
      do: :binary.at(data, pos),
      else: word_start(data, pos - 1)
  end

  defp find_misplaced(_parser, _data, []), do: nil

  defp find_misplaced(parser, data, spots) do
    leading_node? = Regex.match?(@re_leading_node, data)
    leading_alias_key? = Regex.match?(@re_leading_alias_key, data)
    {last_stop, _, _, _} = List.last(spots)

    # アンカーは、feed_anchors/3と同じように、その後の文字の前で処理する
    # 同じ位置なら、調べた後に処理する
    moves =
      for [_anchor, {pos, length}, {next, _}] <- Regex.scan(@re_anchor, data, return: :index),
          next < last_stop,
          do: {next, 1, :move, binary_part(data, pos, length)}

    # startは、次に入力する位置。checkedは、最後に調べたトークンの位置
    Enum.reduce_while(Enum.sort(moves ++ spots), {parser, 0, nil}, fn
      {stop, _order, kind, detail}, {parser, start, checked} ->
        text = binary_part(data, start, stop - start)
        parser = try_text(parser, text)

        if kind == :move do
          {:cont, {move_anchor(parser, detail), stop, checked}}
        else
          {fed_parser, tokens} = newest_tokens(parser)
          position = tokens != [] and token_position(hd(tokens))

          # キーなら、行の始めの、タグやアンカーかエイリアスの後に続くものがある
          key? =
            detail and
              if(match?([{:yamerl_alias, _, _, _} | _], tokens),
                do: leading_alias_key?,
                else: leading_node?
              )

          error =
            if position not in [false, checked], do: misplaced(tokens, fed_parser, detail, key?)

          if error, do: {:halt, error}, else: {:cont, {parser, stop, position || checked}}
        end
    end)
    |> case do
      {message, token} -> {message, token}
      _not_found -> nil
    end
  rescue
    # 本来の処理の結果に任せる
    _error -> nil
  catch
    {:yamerl_exception, _errors} -> nil
  end

  #
  # 最後のトークンが、今の行のタグ、アンカー、エイリアスなら、トークンを新しい順に返す
  # 末尾の数文字を処理させたパーサーも返す
  #
  defp newest_tokens(parser) do
    parser = feed_spaces(parser)
    yamerl_parser(line: line, tokens: queued, last_token: last) = parser
    yamerl_parser(last_tag: tag, last_anchor: anchor) = parser

    # タグとアンカーは、付ける値を待つものとして、トークンの並びから外されていることもある
    # エイリアスは、待っているタグやアンカーを残したまま出力される
    emitted =
      [tag, anchor, last]
      |> Enum.filter(&is_tuple/1)
      |> Enum.sort_by(&token_position/1, :desc)

    tokens =
      case queued do
        [] -> emitted
        [newest | older] -> [newest | Stream.concat(older, emitted) |> Enum.take(4)]
      end

    if match?(
         [{name, ^line, _, _} | _] when name in [:yamerl_tag, :yamerl_anchor, :yamerl_alias],
         tokens
       ),
       do: {parser, tokens},
       else: {parser, []}
  rescue
    # 文字列の中の「!」などでは、空白を補うとエラーになることもある。残りの位置は調べる
    _error -> {parser, []}
  catch
    {:yamerl_exception, _errors} -> {parser, []}
  end

  # エイリアスのすぐ前のタグやアンカー
  # ブロック形式なら、前の行のタグやアンカーは、エイリアスのキーで始まるマップのものかもしれない
  defp misplaced([{:yamerl_alias, _, col, name} = token | older], parser, leading?, key?) do
    block? = not in_flow_collection?(parser)

    property =
      older
      |> Enum.take_while(&property?/1)
      |> Enum.filter(&same_entry?(parser, &1))
      |> List.last()

    cond do
      property == nil or missing_space?(parser, token) ->
        nil

      block? and leading? and key? ->
        nil

      # キーと同じ深さなら、前の行のタグやアンカーは正しく、エイリアスのほうが誤っている
      block? and leading? and col <= bcoll(get_parser_collection(parser), :indent) ->
        {"Unexpected alias \"#{name}\"", token}

      true ->
        {"Unexpected #{property_name(property)} before alias \"#{name}\"", property}
    end
  end

  # 終わった値のすぐ後のタグやアンカー
  defp misplaced([property, previous | older], parser, _leading?, key?) do
    cond do
      not (value_end?(previous) or match?({:yamerl_alias, _, _, _}, previous)) -> nil
      new_key?(parser, property, previous, key?) or missing_space?(parser, previous) -> nil
      # 前の値とエイリアスの間に区切りがなければ、そのエラーに任せる
      adjacent_alias?(parser, previous, List.first(older)) -> nil
      true -> {"Unexpected #{property_name(property)} after a value", property}
    end
  end

  defp misplaced(_tokens, _parser, _leading?, _key?), do: nil

  # 同じ行にある値のすぐ後のエイリアスかどうか
  defp adjacent_alias?(parser, {:yamerl_alias, line, _, _}, previous) when is_tuple(previous),
    do: value_end?(previous) and elem(previous, 1) == line and same_entry?(parser, previous)

  defp adjacent_alias?(_parser, _token, _previous), do: false

  # 「{」の中では、「,」のトークンがないため、前の値のタグやアンカーではないかどうかを調べる
  # 「,」の後なら、キーの候補の始まりが、今の要素の始まりになる
  defp same_entry?(parser, token) do
    yamerl_parser(waiting_for_kvpair: waiting?, ik_stack: [key | _]) = parser
    impl_key(possible: possible?, line: line, col: col) = key

    not (in_flow_collection?(parser) and waiting?) or
      (possible? and token_position(token) >= {line, col})
  end

  # 「*x : 1」の空白を忘れた「*x: 1」かどうか。アンカーがないという、本来のエラーに任せる
  defp missing_space?(parser, {:yamerl_alias, _line, _col, name}) do
    anchors = :get_constr |> yamerl_parser(parser, :token_fun).() |> yamerl_constr(:anchors)

    List.last(name) == ?: and
      not Enum.any?(:dict.fetch_keys(anchors), &match?({^name, _number}, &1))
  end

  defp missing_space?(_parser, _token), do: false

  # 値の後のタグやアンカーが、次のキーのものかどうか
  defp new_key?(parser, token, previous, leading?) do
    collections = [get_parser_collection(parser) | get_parser_parents(parser)]

    if in_flow_collection?(parser) do
      # 「,」の後なら、直前の値は前の要素のものになる
      not same_entry?(parser, previous)
    else
      leading? and
        Enum.any?(
          collections,
          &match?(bcoll(kind: :mapping, indent: i) when i == elem(token, 2), &1)
        )
    end
  end

  defp property_name({:yamerl_tag, _line, _col, _tag}), do: "tag"
  defp property_name({:yamerl_anchor, _line, _col, name}), do: "anchor \"#{name}\""

  defp property?(token), do: is_tuple(token) and elem(token, 0) in [:yamerl_tag, :yamerl_anchor]

  defp token_position(token), do: {original_line(elem(token, 1)), elem(token, 2)}

  # アンカーの後の、@re_anchorの「次の文字」の前まで、関数feedで入力し、残りの入力とともに返す
  defp feed_anchors(parser, data, feed) do
    {parser, start} =
      if String.contains?(data, "&"),
        do:
          @re_anchor
          |> Regex.scan(data, return: :index)
          |> Enum.reduce({parser, 0}, &feed_anchor(&1, &2, data, feed)),
        else: {parser, 0}

    {parser, binary_part(data, start, byte_size(data) - start)}
  end

  # startは、次に入力する位置
  defp feed_anchor([_anchor, {pos, length}, {next, _}], {parser, start}, data, feed) do
    parser = feed.(parser, binary_part(data, start, next - start))
    {move_anchor(parser, binary_part(data, pos, length)), next}
  end

  defp feed_anchor(_other, acc, _data, _feed), do: acc

  #
  # 入力の最後が、アンカーと、その後のbetween（タグと空白）なら、アンカーの行番号を小さくする
  #
  # 空の値の位置は、前の行にある「:」などの位置になることもあるため、どの行よりも小さくする
  # エラーの位置に使われることがあるため、original_line/1で元に戻せるようにする
  # yamerlは末尾の数文字を処理せずに待つことがあるため、空白を補って処理させる
  # 文字列やコメントの中などで、アンカーがなければ、補う前のパーサーを返す
  #
  defp move_anchor(parser, between) do
    {:continue, new_parser} = next_chunk(parser, @spaces, false)
    new_parser = check_warnings(parser, new_parser, @spaces)
    [line: line, column: col] = get_parser_pos(new_parser)
    # 残っている文字は、すべて補った空白
    end_col = col + length(get_parser_chars(new_parser)) - byte_size(@spaces)
    name_end = end_col - length(String.to_charlist(between))

    move = fn
      {:yamerl_anchor, ^line, anchor_col, name} when anchor_col + 1 + length(name) == name_end ->
        {:yamerl_anchor, line * @anchor_line_scale, anchor_col, name}

      token ->
        token
    end

    # アンカーは、タグとともに、出力を待つトークンの先頭か、次のトークンに付けるものとして残っている
    yamerl_parser(tokens: old_tokens, last_anchor: old_anchor, chars_idx: chars_idx) = new_parser
    {newest, rest} = Enum.split(old_tokens, 2)
    tokens = Enum.map(newest, move) ++ rest
    last_anchor = move.(old_anchor)

    if tokens == old_tokens and last_anchor == old_anchor do
      parser
    else
      yamerl_parser(new_parser,
        tokens: tokens,
        last_anchor: last_anchor,
        # 補った空白の分だけ、位置を戻す
        col: col - byte_size(@spaces),
        chars_idx: chars_idx - byte_size(@spaces)
      )
    end
  rescue
    # 本来の処理の結果に任せる
    _error -> parser
  catch
    {:yamerl_exception, _errors} -> parser
  end

  #
  # 値のない「? 」のキーの後に、同じマップのふつうのキーか、字下げが戻る行が続くなら、値を補う
  #
  # yamerl 0.10.0は、このような行に「b: 」のようなキーがあると、FunctionClauseErrorなどに
  # なるか、空のキーを失い、そのタグやアンカーを次のキーに付ける。値を省かずに「:」だけの行が
  # あれば、正しく読める
  # 読める入力の結果を変えないように、必ずそうなる場合で、補えば読める場合だけ補う
  #
  defp close_pending_keys(parser, data) do
    with [_ | _] = colls <- pending_colls(parser, data) do
      result = try_line(parser, data)

      if new_key?(result, data, colls),
        # キーが失われる。タグが空の値に合わなければ、「:」だけの行があるときと同じエラーにする
        do: close_colls(parser, colls),
        else: close_failed_key(parser, data, colls, result)
    else
      [] -> parser
    end
  end

  defp close_failed_key(parser, data, colls, result) when result in [:crash, :error] do
    new_parser = close_colls(parser, colls)

    case try_line(new_parser, data) do
      # 補った値ではなく、不正な値などが原因なら、それを示す
      :crash ->
        if known_crash?(new_parser, data), do: new_parser, else: parser

      # yamerlが示すエラーは、値を補うと次のキーとして読める場合のほかは、そのままにする
      new_result when result == :error ->
        if new_key?(new_result, data, colls), do: new_parser, else: parser

      _ ->
        new_parser
    end
  rescue
    # 値を補えない場合は、本来の処理の結果に任せる
    Exyaml.ParseError -> parser
  end

  defp close_failed_key(parser, _data, _colls, _result), do: parser

  defp known_crash?(parser, data) do
    try_text(parser, data <> @flush)
    false
  rescue
    _error -> false
  catch
    {:yamerl_exception, errors} -> match?([{_, _, _, _, _, :crash, _, _}], errors)
  end

  defp close_colls(parser, colls),
    do: Enum.reduce(colls, parser, &close_pending_key(bcoll(&1, :indent), &2))

  # 値のない「? 」のキーで終わり、次の行で閉じるか、次の行のキーが続くマップ（内側から順に）
  defp pending_colls(parser, data) do
    # yamerlは末尾の数文字を処理せずに待つことがあり、その中に「?」や「:」があると、今の状態だけでは
    # 分からない。時間がかからないように、値のないキーがありうる場合だけ、残りを処理させてみる
    unread = unread_chars(parser)

    maybe_pending? =
      not inside_flow?(parser, unread) and
        (?? in unread or pending_colls_now(parser, data) != [])

    with true <- maybe_pending?,
         parser when is_tuple(parser) <- try_line(parser, ""),
         false <- key_required?(parser) do
      pending_colls_now(parser, data)
    else
      _ -> []
    end
  end

  # まだ処理していない文字で閉じられる数より深く、「{」や「[」の中にいるかどうか
  # 「[a: 1]」の中の組（single_mapping）は、リストと同じ「]」で閉じるので、数えない
  defp inside_flow?(parser, unread) do
    closers = Enum.count(unread, &(&1 in [?], ?}]))

    [get_parser_collection(parser) | get_parser_parents(parser)]
    |> Stream.reject(&match?(fcoll(kind: :single_mapping), &1))
    |> Enum.take(closers + 1)
    |> Enum.all?(&match?(fcoll(), &1))
  end

  defp pending_colls_now(parser, data) do
    indent = indent_of(data)

    for bcoll(kind: :mapping, indent: coll_indent, kidx: key_index, vidx: value_index) = coll <-
          [get_parser_collection(parser) | get_parser_parents(parser)],
        key_index > value_index,
        coll_indent > indent or (coll_indent == indent and not Regex.match?(@re_not_key, data)),
        do: coll
  end

  # 行の最初の文字の位置（1から始まる）
  defp indent_of(data), do: byte_size(data) - byte_size(String.trim_leading(data, " ")) + 1

  # 1行を、feed_line/3と同じように試しに読ませる
  # yamerlは末尾の数文字を処理せずに待つことがあるため、改行を続ける
  defp try_line(parser, data) do
    {parser, rest} = feed_anchors(parser, data, &try_text/2)
    # 警告は、呼び出し元で調べるために残す
    {:continue, parser} = next_chunk(parser, rest <> @flush, false)
    parser
  rescue
    _error in [ArgumentError, FunctionClauseError] -> :crash
    _error -> :error
  catch
    {:yamerl_exception, [{_, _, _, _, _, :crash, _, _}]} -> :crash
    {:yamerl_exception, _errors} -> :error
  end

  # 試しに読ませる。警告は、本来の処理で調べるので、ここでは消す（check_warnings/3）
  defp try_text(parser, text) do
    {:continue, parser} = next_chunk(parser, text, false)
    yamerl_parser(parser, errors: [])
  end

  # 1行を試しに読ませた結果、その行の深さのマップに、値のないキーより後のキーができたかどうか
  defp new_key?(result, _data, _colls) when is_atom(result), do: false

  defp new_key?(parser, data, colls) do
    indent = indent_of(data)
    bcoll(kind: :mapping, kline: pending_line) = List.last(colls)

    Enum.any?(
      [get_parser_collection(parser) | get_parser_parents(parser)],
      &match?(
        bcoll(kind: :mapping, indent: ^indent, kline: line) when line > pending_line,
        &1
      )
    )
  end

  defp close_pending_key(indent, parser) do
    line = String.duplicate(" ", indent - 1) <> ":\n" <> @flush
    {[], parser} = parser_next(parser, line, [])
    # 補った行の分だけ、エラーの位置がずれないようにする
    [line: line_number, column: _col] = get_parser_pos(parser)
    yamerl_parser(parser, line: line_number - 1 - String.length(@flush))
  end

  #
  # 「k:」と同じ深さのリストの後に、「-l: 1」のような「-」で始まるキーが続くなら、リストを閉じる
  #
  # yamerl 0.10.0は、「-」の後に空白がなくても、リストの要素が続くとみなす
  # キーの位置に仮のアンカーを読ませて、リストを閉じさせ、アンカーだけを取り除く
  # 後の処理が、ほかのキーと同じように行を調べられるように、位置は行の始めに戻す
  #
  defp close_list(parser, data) do
    with [_, blanks] <- Regex.run(@re_dash_text, data),
         ended when is_tuple(ended) <- try_line(parser, ""),
         # 「{」や「[」の中の行は、外側のリストを閉じない
         bcoll() <- get_parser_collection(ended),
         true <- list_at?(ended, byte_size(blanks) + 1),
         anchor = blanks <> "&x" <> @spaces,
         {:continue, fed} <- next_chunk(parser, anchor, false),
         yamerl_parser(
           tokens: [{:yamerl_anchor, _, _, ~c"x"} | tokens],
           tks_queued: queued,
           ik_stack: [_key | keys],
           col: col,
           chars_idx: chars_idx
         ) <- fed do
      yamerl_parser(check_warnings(parser, fed, anchor),
        tokens: tokens,
        tks_queued: queued - 1,
        # アンカーがキーの始まりとみなされ、その後にはキーを置けなくなるため、元に戻す
        ik_stack: [impl_key() | keys],
        ik_allowed: true,
        # 補った分だけ、位置を戻す
        col: col - byte_size(anchor),
        chars_idx: chars_idx - byte_size(anchor)
      )
    else
      _ -> parser
    end
  rescue
    # 本来の処理の結果に任せる
    _error -> parser
  catch
    # 「- !!int」のように、リストの最後の空の値が不正な場合など。次の行ではなく、それを示す
    {:yamerl_exception, errors} ->
      errors
      |> first_error()
      |> explain_adjacent_value(parser, data, false)
      |> raise_parse_error()
  end

  # 字下げがindentの、終わっていないリストがあるかどうか
  defp list_at?(parser, indent) do
    Enum.any?(
      [get_parser_collection(parser) | get_parser_parents(parser)],
      &match?(bcoll(kind: :sequence, indent: ^indent), &1)
    )
  end

  # yamerlが処理せずに待っている末尾の数文字を、空白を補って処理させる。残る文字は、すべて補った空白
  defp feed_spaces(parser) do
    {:continue, new_parser} = next_chunk(parser, @spaces, false)
    new_parser = check_warnings(parser, new_parser, @spaces)
    yamerl_parser(col: col, chars_idx: chars_idx) = new_parser

    # 補った空白の分だけ、位置を戻す
    yamerl_parser(new_parser,
      col: col - byte_size(@spaces),
      chars_idx: chars_idx - byte_size(@spaces)
    )
  end

  #
  # 入力の終わりに、パーサーへ渡すデータ
  #
  # 閉じていない「{」や「[」の中の「:」で入力が終わると、yamerl 0.10.0の処理が終わらない
  # 空白を補うと、閉じていないことを示すエラーになる
  # 改行を補うと、エラーの位置が、入力にない行になることがある
  # ほかの場合に補うと、リテラルブロックなどの値が変わってしまう
  #
  # ブロック形式のリストの「-」や、マップのキーの「?」で入力が終わると、yamerl 0.10.0は
  # 文字列とみなす。空白を補うと、改行がある場合と同じように、リストの要素やキーになる
  #
  defp last_chunk(parser) do
    supply_space? =
      case last_char(parser) do
        ?: -> unclosed_flow?(parser)
        ?- -> block_indicator?(parser, :yamerl_sequence_entry)
        ?? -> block_indicator?(parser, :yamerl_mapping_key)
        _ -> false
      end

    if supply_space?, do: " ", else: ""
  end

  # 特別な処理が必要な「:」「-」「?」は、続きを読むまで意味が決まらないため、未処理で残っている
  # リテラルブロックなどの文字も残っていることがあるので、これだけでは判定できない
  defp last_char(parser) do
    case get_parser_raw_data(parser) do
      "" -> parser |> get_parser_chars() |> List.last()
      raw_data -> :binary.last(raw_data)
    end
  end

  #
  # 「{」や「[」が閉じていないかどうかを、改行が続く場合の処理を試して調べる
  #
  # yamerlは末尾の数文字を処理せずに待つことがあるため、今の状態だけでは分からない
  # 試した結果のパーサーは使わないので、元の処理には影響しない
  # 改行が続いてもエラーになる場合は、必ずエラーになる入力とみなす
  #
  defp unclosed_flow?(parser) do
    {:continue, parser} = next_chunk(parser, @flush, false)
    in_flow_collection?(parser)
  rescue
    FunctionClauseError -> true
    # 複製できる値の数を超えた場合
    Exyaml.ParseError -> true
    # 途中で切れたエスケープに改行が続いた場合など。本来の処理の結果に任せる
    _error -> false
  catch
    {:yamerl_exception, _errors} -> true
  end

  #
  # 入力の最後の「-」や「?」が、リストの要素やキーになるかどうかを、改行が続く場合の処理を試して調べる
  #
  # そうなる場合は、最後の行にあるその文字が、最後のトークンになる
  # 改行が続くとエラーになる場合は、改行がなくても同じエラーになるようにする
  #
  defp block_indicator?(parser, token_name) do
    {:continue, parser} = next_chunk(parser, @flush, false)
    # 残っている文字は、すべて補った改行
    [line: line, column: _col] = get_parser_pos(parser)
    last_line = line + length(get_parser_chars(parser)) - String.length(@flush)
    match?({^token_name, ^last_line, _col}, get_parser_token(parser))
  rescue
    Exyaml.ParseError -> true
    # 本来の処理の結果に任せる
    _error -> false
  catch
    {:yamerl_exception, _errors} -> true
  end

  #
  # yamerlに入力を与える。直接呼び出さずに、必ずこれを使う
  #
  # %YAMLの版と、「|」や「>」の後の字下げの数が大きすぎれば、長い数字を読み終える前にエラーにする
  #
  defp next_chunk(parser, data, last?) do
    {parser, start} =
      if byte_size(data) > 100,
        do:
          @re_long_digits
          |> Regex.scan(data, return: :index)
          |> Enum.reduce({parser, 0}, fn [{pos, length}], {parser, start} ->
            stop = pos + length

            {:continue, parser} =
              feed_escapes(parser, binary_part(data, start, stop - start), false)

            {parser, stop}
          end),
        else: {parser, 0}

    feed_escapes(parser, binary_part(data, start, byte_size(data) - start), last?)
  end

  #
  # 値に変換できない文字のエスケープがありうる入力を、与える前のパーサーと一緒に残す
  #
  # yamerl 0.10.0は、そのまま受け入れる。エラーになるのは、文字列の値に変換するとき
  # 時間がかからないように、位置は、エラーになったときにだけ調べる（bad_escape_position/2）
  #
  defp feed_escapes(parser, data, last?) do
    spots =
      if byte_size(data) >= @bad_escape_size and String.contains?(data, "\\"),
        do: Regex.scan(@re_bad_escape, data, return: :index),
        else: []

    with {:continue, new_parser} when spots != [] <- feed_chunk(parser, data, last?) do
      chunks = [{parser, data, spots} | escape_chunks(parser)]
      {:continue, save_option(new_parser, :escape_chunks, chunks)}
    end
  end

  #
  # yamerlに入力を与える。正しい入力が、二重のタグとみなされたら、タグを戻しながら与え直す
  #
  # yamerl 0.10.0は、付ける値を待っているタグがあるときに次のタグを読むと、すぐに二重のタグとみなす
  # 「k: !!map」の次の行の「{a: !!str b}」のように、値がキーかもしれない間は、タグはまだ付いていない
  # 本当に二重のタグなら、トークンを順に出力するときにもエラーになるので、そちらだけで調べさせる
  #
  defp feed_yamerl(parser, data, last?) do
    feed_colons(parser, data, last?)
  catch
    {:yamerl_exception, errors} = exception ->
      if Enum.any?(errors, &match?({_, _, _, _, _, :multiple_tag_properties, _, _}, &1)),
        do: feed_tags(parser, data, last?),
        else: throw(exception)
  end

  # 「!」が処理される前に、必ずタグを戻せるように、その付近だけを1文字ずつ与える
  # 待っているタグがあると、「[a,, b]」のような空の要素もエラーにならないため、「,」でも同じようにする
  # ただし、エラーにならないまま読み終えた行や、「b: 1」の直後の「,,」では、防げない
  # 入力の終わりでは、待っていた数文字がまとめて処理されるため、空白を補い、その分だけ位置を戻す
  defp feed_tags(parser, data, last?) do
    padding = if last?, do: @spaces, else: ""

    parser =
      for [piece | near_tag] <- Regex.scan(@re_tag_piece, data <> padding),
          text <- if(near_tag == [], do: [piece], else: String.codepoints(piece)),
          reduce: parser do
        parser ->
          {:continue, parser} = parser |> requeue_last_tag() |> feed_colons(text, false)
          parser
      end

    yamerl_parser(col: col) = parser

    if last?,
      do: parser |> yamerl_parser(col: col - byte_size(padding)) |> feed_colons("", true),
      else: {:continue, parser}
  end

  # 付ける値を待っているタグを、出力を待つトークンの先頭に戻す
  # 次のトークンを出力するときに、もう一度取り出される
  defp requeue_last_tag(yamerl_parser(last_tag: :undefined) = parser), do: parser

  defp requeue_last_tag(parser) do
    yamerl_parser(last_tag: tag, tokens: tokens, tks_queued: queued, tks_first_idx: first) =
      parser

    yamerl_parser(parser,
      last_tag: :undefined,
      # 新しい順に並んでいる
      tokens: tokens ++ [tag],
      tks_queued: queued + 1,
      tks_first_idx: first - 1
    )
  end

  #
  # yamerl 0.10.0は、「{"q":x}」の「:」をマップの値の印とみなすために、直前の値が引用符付きか括弧かを
  # 覚えている。「,」を読んでも忘れないため、「["q", :x]」の「:」も、値の印とみなす
  #
  # 「:」が処理される前に、必ず忘れさせられるように、その付近だけを1文字ずつ与える
  #
  defp feed_colons(parser, data, last?) do
    # 時間がかからないように、ありうる入力だけを調べる
    spots =
      if String.contains?(data, [",:", " :", "\t:"]) or match?(":" <> _, data),
        do: Regex.scan(@re_colon_after_comma, data, return: :index),
        else: []

    {parser, start} =
      for [{pos, _}, {text, length}] <- spots, reduce: {parser, 0} do
        {parser, start} ->
          # 「"q",:x,:y」のように、前の範囲と重なることがある
          pos = max(pos, start)
          parser = feed_before_colon(parser, binary_part(data, start, pos - start))
          near = binary_part(data, pos, text + length - pos)

          {near |> String.codepoints() |> Enum.reduce(parser, &feed_before_colon(&2, &1)),
           text + length}
      end

    parser |> forget_last_value() |> feed_numbered(binary_slice(data, start..-1//1), last?)
  end

  defp feed_before_colon(parser, data) do
    {:continue, parser} = parser |> forget_last_value() |> feed_numbered(data, false)
    parser
  end

  # 「,」の後で、まだ次の要素がなければ、前の値が何だったかを忘れさせる
  defp forget_last_value(yamerl_parser(last_is_json_like: true) = parser) do
    if entry_expected?(parser),
      do: yamerl_parser(parser, last_is_json_like: false),
      else: parser
  end

  defp forget_last_value(parser), do: parser

  # 「,」か、「{」や「[」の後で、まだ次の要素がないかどうか
  defp entry_expected?(parser) do
    yamerl_parser(pending_entry: entry?, waiting_for_kvpair: pair?, ik_stack: keys) = parser
    entry? or (pair? and not match?([impl_key(possible: true) | _], keys))
  end

  #
  # yamerl 0.10.0は、キーかもしれない値のトークンの番号を覚えておき、後で「:」があれば、そこに
  # キーの印を入れる。「k: [{a}, b: 1]」や「- {a}」の次の行の「b: 1」のように、番号を覚えた後で、
  # 前の空の値を補うと、番号がずれて、ArgumentErrorになる
  #
  # ずれたら、ずれる所だけを1文字ずつ与え直して、番号を直す。ずれたまま続けると、後で覚えた正しい
  # 番号と混ざって直せなくなるため、例外にならなくても、必ずここで直す
  #
  @piece_size 1024

  defp feed_numbered(parser, data, last?) do
    case :yamerl_constr.next_chunk(parser, data, last?) do
      {:continue, new_parser} = result ->
        if key_shift(new_parser) == 0, do: result, else: feed_shifted(parser, data, last?)

      docs ->
        docs
    end
  rescue
    ArgumentError -> feed_shifted(parser, data, last?)
  end

  defp feed_shifted(parser, data, last?) do
    parser = feed_shifted(parser, data)
    if last?, do: end_shifted(parser), else: {:continue, parser}
  end

  # 長い行でも時間がかからないように、分けて与え、ずれる部分だけを1文字ずつ与え直す
  defp feed_shifted(parser, data) do
    case split_piece(data, @piece_size) do
      {"", ""} -> parser
      {piece, rest} -> parser |> feed_piece(piece) |> feed_shifted(rest)
    end
  end

  defp feed_piece(parser, piece) do
    {:continue, new_parser} = :yamerl_constr.next_chunk(parser, piece, false)
    if key_shift(new_parser) == 0, do: new_parser, else: feed_chars(parser, piece)
  rescue
    ArgumentError -> feed_chars(parser, piece)
  end

  defp feed_chars(parser, piece) do
    for char <- String.codepoints(piece), reduce: parser do
      parser ->
        {:continue, parser} = :yamerl_constr.next_chunk(parser, char, false)
        shift_keys(parser, key_shift(parser))
    end
  end

  # 文字の途中では分けない
  defp split_piece(data, size) do
    case data do
      <<_piece::binary-size(^size), byte, _rest::binary>> when byte in 0x80..0xBF ->
        split_piece(data, size + 1)

      <<piece::binary-size(^size), rest::binary>> ->
        {piece, rest}

      _ ->
        {data, ""}
    end
  end

  # 入力の終わりでは、待っていた数文字がまとめて処理されるため、その間に番号を直せない
  # それで例外になるなら、先に空白を補って処理させる。補った分だけ、位置を戻す
  defp end_shifted(parser) do
    :yamerl_constr.next_chunk(parser, "", true)
  rescue
    ArgumentError ->
      yamerl_parser(col: col) = parser = feed_shifted(parser, @spaces)
      :yamerl_constr.next_chunk(yamerl_parser(parser, col: col - byte_size(@spaces)), "", true)
  end

  # 番号のずれ。キーかもしれない値のうち、最も外側のものは、出力を待つトークンの先頭にある
  defp key_shift(yamerl_parser(ik_stack: keys, tks_first_idx: first)) do
    keys
    |> Enum.reduce(first, fn
      impl_key(possible: true, token_idx: index), _outer -> index
      _key, index -> index
    end)
    |> then(&max(first - &1, 0))
  end

  defp shift_keys(parser, 0), do: parser

  defp shift_keys(yamerl_parser(ik_stack: keys) = parser, shift) do
    keys =
      Enum.map(keys, fn
        impl_key(possible: true, token_idx: index) = key ->
          impl_key(key, token_idx: index + shift)

        key ->
          key
      end)

    yamerl_parser(parser, ik_stack: keys)
  end

  # 後に読んだものほど、前に並んでいる
  defp escape_chunks(parser), do: saved_option(parser, :escape_chunks) || []

  # startから始まる文字列の中の、値に変換できない最初のエスケープの位置
  # 分からなければ、文字列の始まりの位置を示す
  defp bad_escape_position(chunks, start) do
    chunks
    |> Enum.reverse()
    |> Enum.find_value(start, fn {parser, data, spots} ->
      find_bad_escape(parser, data, spots, start)
    end)
  end

  # エスケープごとに区切って読ませる。エラーの種類が変わることがあるので、本来の処理では区切らない
  defp find_bad_escape(parser, data, spots, start) do
    Enum.reduce_while(spots, {parser, 0}, fn [{pos, length}], {parser, from} ->
      stop = pos + length
      {:continue, parser} = feed_chunk(parser, binary_part(data, from, stop - from), false)

      if bad_escape?(parser, start) do
        [line: line, column: col] = get_parser_pos(parser)
        {:halt, {:found, {line, col - length}}}
      else
        {:cont, {parser, stop}}
      end
    end)
    |> case do
      {:found, position} -> position
      _ -> nil
    end
  rescue
    _error -> nil
  catch
    {:yamerl_exception, _errors} -> nil
  end

  # startから始まる文字列の、最後に読んだ文字が、値に変換できないものかどうか
  defp bad_escape?(parser, {line, col}) do
    Enum.any?(parser_env(parser), fn
      {:flow_scalar_ctx, _style, ^line, ^col, _, _, _, _, _, [char | _]} ->
        char in 0xDC00..0xDFFF or char > 0x10FFFF

      _ ->
        false
    end)
  end

  defp feed_chunk(parser, data, last?) do
    with {:continue, new_parser} <- feed_yamerl(parser, data, last?) do
      check_header_number(new_parser)

      if pending_surrogate?(new_parser),
        do: {:continue, save_option(new_parser, :surrogate, surrogate_position(parser, data))},
        else: {:continue, new_parser}
    end
  catch
    {:yamerl_exception, errors} ->
      throw({:yamerl_exception, move_surrogate_error(errors, parser, data)})
  end

  #
  # 下位サロゲートがないエラーの位置を、上位サロゲートのエスケープの始まりにする
  #
  # yamerl 0.10.0は、続くエスケープをすべて読んでから気付くため、その後の位置を示す。行が違うこともある
  # 表示するのは最初のエラーだけなので、位置もそのエラーについて1回だけ調べる
  #
  defp move_surrogate_error(errors, parser, data) do
    with {_, _, message, _line, _col, :invalid_surrogate_pair = name, _token, extra} <-
           first_error(errors),
         {line, col} <- surrogate_position(parser, data) do
      [{:yamerl_parsing_error, :error, message, line, col, name, :undefined, extra}]
    else
      _ -> errors
    end
  end

  #
  # dataを1文字ずつ与えて、下位サロゲートがまだない上位サロゲートの、エスケープの始まりの位置を調べる
  #
  # 直前のパーサーは、「\」の次の文字の位置で待っている
  #
  defp surrogate_position(parser, data) do
    data
    |> String.codepoints()
    |> Enum.reduce_while({parser, saved_option(parser, :surrogate)}, fn char,
                                                                        {parser, position} ->
      try do
        {:continue, new_parser} = feed_yamerl(parser, char, false)

        if pending_surrogate?(new_parser) and not pending_surrogate?(parser) do
          [line: line, column: col] = get_parser_pos(parser)
          {:cont, {new_parser, {line, col - 1}}}
        else
          {:cont, {new_parser, position}}
        end
      rescue
        _error -> {:halt, {parser, position}}
      catch
        {:yamerl_exception, _errors} -> {:halt, {parser, position}}
      end
    end)
    |> elem(1)
  end

  # 下位サロゲートがまだない上位サロゲートがあるかどうか
  defp pending_surrogate?(parser) do
    Enum.any?(parser_env(parser), fn
      {:flow_scalar_ctx, _style, _line, _col, _endline, _endcol, surrogate, _, _, _} ->
        surrogate != :undefined

      _ ->
        false
    end)
  end

  # 後の行でエラーになることもあるので、yamerlが使わない設定として、パーサーに位置を残す
  defp save_option(parser, name, value) do
    options = List.keystore(yamerl_parser(parser, :options), name, 0, {name, value})
    yamerl_parser(parser, options: options)
  end

  defp saved_option(parser, name), do: yamerl_parser(parser, :options)[name]

  # 処理を続けるための無名関数の環境に、途中まで読んだものが入っている
  defp parser_env(parser) do
    with state when is_function(state) <- yamerl_parser(parser, :stream_state),
         {:env, env} <- Function.info(state, :env),
         do: env,
         else: (_ -> [])
  end

  # 途中まで読んだ数を調べる
  defp check_header_number(parser) do
    Enum.each(parser_env(parser), fn
      {:yaml_directive_ctx, line, col, major, minor}
      when (is_integer(major) and major >= @header_number_limit) or
             (is_integer(minor) and minor >= @header_number_limit) ->
        throw_yamerl_error(@version_message, line, col, :header_number)

      {:block_scalar_hd_ctx, _style, line, col, _chomp, {:tmp, indent}, _in_comment}
      when indent >= @header_number_limit ->
        throw_yamerl_error("Invalid block scalar indentation", line, col, :header_number)

      _ ->
        :ok
    end)
  end

  # yamerlのエラーと同じように扱われる。先に見つかる誤りがあれば、それを示す
  #
  # nameは、エラーの種類（try_line/2、hidden_cause?/2）
  #
  #   :header_number    大きすぎる数
  #   :crash            yamerlの例外の原因が分かったもの
  #   :unknown_alias    アンカーのないエイリアス
  #   :unexpected_alias 置けない位置にあるエイリアス
  #   :directive        前に「...」がないディレクティブ
  defp throw_yamerl_error(message, line, col, name) do
    error = {:yamerl_parsing_error, :error, message, line, col, name, :undefined, []}
    throw({:yamerl_exception, [error]})
  end

  #
  # 入力をパーサに与えて処理を進める
  #
  defp parser_next(parser, data, doc) do
    try do
      case next_chunk(parser, data, is_nil(doc)) do
        #
        # doc が nil以外の場合、docと新しい状態のパーサを返す
        #
        {:continue, new_parser} ->
          {doc, check_warnings(parser, new_parser, data)}

        #
        # doc が nilの場合、最後の入力として、解析結果と、次のパーサーに引き継ぐものを返す
        #
        [carried | result_doc] ->
          # 新しいパーサーは返らないので、最後の数文字で見つかる警告は、試して調べる
          check_multi_line_keys(parser, data)
          {Enum.map(result_doc, &{&1, escape_chunks(parser)}), carried}
      end
    rescue
      FunctionClauseError ->
        stacktrace = __STACKTRACE__
        # 先に複数行のキーがあれば、それを示す。ほかのエラーでも同じ
        check_multi_line_keys(parser, data)
        raise_crash_error(stacktrace, parser, data, is_nil(doc))

      ArgumentError ->
        check_multi_line_keys(parser, data)
        #
        # yamerl 0.10.0が、キーの印を入れる位置を誤った場合。feed_shifted/3で直しているので、
        # 起きるのは、まだ分かっていない原因のときだけ
        #
        # 括弧の閉じ間違いなど、先に見つかるエラーがあれば、それを示す
        # 正しい入力のことも、示す位置がキーではないこともあるため、どちらでも正しい表現にする
        #
        [impl_key(line: line, col: col) | _] =
          parser |> feed_until_crash(data) |> yamerl_parser(:ik_stack)

        raise Exyaml.ParseError, message: "Unexpected or unsupported text", line: line, col: col

      ErlangError ->
        check_multi_line_keys(parser, data)
        #
        # 「\x0g」のように、エスケープの中に16進数ではない文字があると、
        # yamerl 0.10.0は、どの条件にも当てはまらず、if_clause のエラーになる
        #
        # 直前のパーサーは、「\」の次の文字の位置で待っている
        #
        [line: line, column: col] = parser |> feed_until_crash(data) |> get_parser_pos()
        raise_escape_error({line, col - 1})
    catch
      {:yamerl_exception, errors} ->
        check_multi_line_keys(parser, data)
        error = first_error(errors)
        check_cut_escape(error, parser)
        raise_hidden_error(error, parser, data, is_nil(doc))

        error
        |> explain_directive(parser)
        |> explain_adjacent_value(parser, data, is_nil(doc))
        |> raise_parse_error()
    end
  end

  #
  # parserにdataを与えた後のnew_parserの警告を調べ、エラーにするべきものがなければ、空にして返す
  #
  # 警告は、記録される直前のパーサーがないと、正しく調べられない。後に残さないように、
  # 与えた結果のパーサーを使い続けるところでは、必ず呼び出す
  #
  defp check_warnings(parser, new_parser, data) do
    # 1行ずつでは分からないこともあるので、エラーにする前に、1文字ずつ試して確かめる
    if multi_line_key(parser, new_parser), do: check_multi_line_keys(parser, data)
    yamerl_parser(new_parser, errors: [])
  end

  #
  # 「? 」のないキーが複数行にわたっていれば、エラーにする
  #
  # yamerl 0.10.0は、警告を記録するだけで、キーとして受け入れる
  #
  # 1文字ずつ与えて、警告が増える直前のパーサーで調べる
  # 入力の終わりで処理される文字が残っていることもあるため、改行を続ける
  #
  defp check_multi_line_keys(parser, data) do
    Enum.reduce_while(String.codepoints(data <> @flush), parser, fn char, parser ->
      with {:ok, new_parser} <- feed_char(parser, char),
           nil <- multi_line_key(parser, new_parser) do
        {:cont, yamerl_parser(new_parser, errors: [])}
      else
        :error ->
          {:halt, parser}

        {line, col} ->
          raise Exyaml.ParseError,
            message: ~s(Key without "? " spans several lines),
            line: line,
            col: col
      end
    end)
  end

  # ほかのエラーになるときは、:errorを返す
  defp feed_char(parser, char) do
    {:continue, new_parser} = next_chunk(parser, char, false)
    {:ok, new_parser}
  rescue
    _error -> :error
  catch
    {:yamerl_exception, _errors} -> :error
  end

  #
  # new_parserの警告のうち、エラーにするべきキーの位置。なければnil
  #
  # YAML 1.2では、「{」の中のキーは複数行でもよい。入力を与える前のparserから、
  # キーを直接含むコレクションを調べる。キーの始まりがまだ処理されていなければ、分からないので、
  # 「{」の中ではないとみなす
  #
  defp multi_line_key(parser, new_parser) do
    new_parser
    |> yamerl_parser(:errors)
    |> Enum.find_value(fn
      # 名前は、1024文字を超えるキーの警告と同じなので、メッセージで見分ける
      {_, _type, @multi_line_key_warning, line, col, :invalid_implicit_key, _token, _extra} ->
        if not match?(fcoll(kind: :mapping), key_collection(parser, line, col)), do: {line, col}

      _ ->
        nil
    end)
  end

  # 指定の位置で始まるキーを、直接含むコレクション
  # ik_stackには、解析中のコレクションごとに、キーになりうる値の位置が並んでいる
  defp key_collection(parser, line, col) do
    yamerl_parser(parser, :ik_stack)
    |> Enum.zip([get_parser_collection(parser) | get_parser_parents(parser)])
    |> Enum.find_value(fn {key, coll} ->
      if match?(impl_key(line: ^line, col: ^col), key), do: coll
    end)
  end

  #
  # yamerlの中で FunctionClauseError になった原因を、例外が起きた関数から調べて、エラーにする
  #
  # 引数は、残りの文字、行、列の順に始まる
  #
  # マップの最初のキーが空で、「:」だけが書かれている場合。正しい入力のことも、不正なこともある
  defp raise_crash_error(
         [{:yamerl_parser, :parse_mapping_value, [_chars, line, col | _], _} | _],
         parser,
         _data,
         _last?
       ) do
    hidden = hide_colon(parser, line, col)

    # 「- [1] x」の「x」のように、前の行の誤りが、まだ処理されずに残っていれば、それを示す
    # 空白を渡すのは、last_chunk/1と同じ理由
    with {:error, {_, _, _, _, _, name, _, _} = error} <-
           syntax_error(hidden, " ", true),
         true <- error_position(error) < {line, col},
         true <-
           name in [
             :unexpected_token,
             :expected_sequence_entry_or_mapping_key_not_found,
             :multiple_tag_properties,
             :multiple_anchor_properties
           ],
         do:
           error
           |> explain_directive(parser)
           |> explain_adjacent_value(hidden, " ", true)
           |> raise_parse_error()

    raise Exyaml.ParseError,
      message: ~s(Unexpected or unsupported ":" without a key on the same line),
      line: line,
      col: col
  end

  # 不正な文字が含まれていた場合
  defp raise_crash_error(
         [{:yamerl_parser, _name, [[_ | _], line, col | _], _} | _],
         _parser,
         _data,
         _last?
       ),
       do: raise(Exyaml.ParseError, message: "Invalid character found", line: line, col: col)

  # 「%TAG !e!」の後に、定義の中身も空白もない場合。ほかの%TAGの誤りと同じエラーにする
  defp raise_crash_error(
         [{:lists, :reverse, _, _}, {:yamerl_parser, name, _, _} | _],
         parser,
         data,
         _last?
       )
       when name in [:parse_tag_directive_prefix, :queue_tag_directive] do
    [line: line, column: _col] = parser |> feed_until_crash(data) |> get_parser_pos()

    raise Exyaml.ParseError,
      message: "Invalid tag prefix in TAG directive",
      line: line,
      col: 1
  end

  # トークンから値を作る処理で例外になった場合。構文の誤りの影響なら、それを示す
  defp raise_crash_error(_stacktrace, parser, data, last?) do
    case syntax_error(parser, data, last?) do
      {:error, error} ->
        error |> explain_adjacent_value(parser, data, last?) |> raise_parse_error()

      {:crash, stacktrace} ->
        raise_crash_error(stacktrace, parser, data, last?)

      nil ->
        :ok
    end

    with {line, col} <- find_second_key(parser, data, last?),
         do: raise_missing_comma("?", line, col)

    # yamerlが前の行の終わりを処理せずに待っていることもあるので、例外になる直前の行を調べる
    last_parser = if last?, do: parser, else: feed_until_crash(parser, data)
    [line: line, column: _col] = get_parser_pos(last_parser)
    raise Exyaml.ParseError, message: "Unexpected or unsupported text", line: line
  end

  # yamerlの例外を変えたエラーより前に、構文の誤りがあれば、それを示す
  defp raise_hidden_error({_, _, _, _, _, name, _, _} = error, parser, data, last?)
       when name in [:crash, :unknown_alias, :unexpected_alias, :directive] do
    with {:error, hidden} <- syntax_error(parser, data, last?),
         true <- hidden_cause?(hidden, error),
         do: raise_parse_error(hidden)
  end

  defp raise_hidden_error(_error, _parser, _data, _last?), do: :ok

  # 置けない位置にあるとされたエイリアスは、後に「}」がないことが原因のこともある
  defp hidden_cause?(
         {_, _, _, _, _, :unfinished_flow_collection, _, _},
         {_, _, _, _, _, :unexpected_alias, _, _}
       ),
       do: true

  # 「a: !!str」の次の行の「!!str 'b' *y」のように、キーの後に誤りがあると、キーとみなされず、
  # 前の行のタグとの二重のタグにもなる
  defp hidden_cause?({_, _, _, _, _, :multiple_tag_properties, _, _}, _error), do: false
  defp hidden_cause?(hidden, error), do: error_position(hidden) < error_position(error)

  #
  # 値を作らずに、もう一度読ませて、構文の誤りを調べる
  #
  # 閉じていない「{」や「[」などがあると、その影響で、値を作る処理が先に例外になることがある
  #
  defp syntax_error(parser, data, last?) do
    token_fun = yamerl_parser(parser, :token_fun)
    parser = yamerl_parser(parser, token_fun: &ignore_token(token_fun, &1))
    # 末尾の数文字が処理されずに残らないようにする
    data = if last?, do: data, else: data <> @flush

    try do
      next_chunk(parser, data, last?)
      nil
    rescue
      FunctionClauseError ->
        # raise_crash_error/4で原因の分かる場合だけ。同じ処理を繰り返さないようにする
        with [{:yamerl_parser, _, [[_ | _] | _], _} | _] = stacktrace <- __STACKTRACE__,
             do: {:crash, stacktrace},
             else: (_ -> nil)

      _error ->
        nil
    catch
      {:yamerl_exception, errors} -> {:error, first_error(errors)}
    end
  end

  # その位置の「:」が、yamerlが処理せずに待っている末尾の数文字にあれば、そこから後を空白に置き換える
  defp hide_colon(parser, line, col) do
    chars = blank_from(get_parser_chars(parser), get_parser_pos(parser), line: line, column: col)
    yamerl_parser(parser, chars: chars)
  end

  defp blank_from([?: | _] = chars, pos, pos), do: Enum.map(chars, fn _ -> ?\s end)

  defp blank_from([?\n | chars], [line: line, column: _col], pos),
    do: [?\n | blank_from(chars, [line: line + 1, column: 1], pos)]

  defp blank_from([char | chars], [line: line, column: col], pos),
    do: [char | blank_from(chars, [line: line, column: col + 1], pos)]

  defp blank_from([], _start, _pos), do: []

  defp ignore_token(_token_fun, token) when is_tuple(token), do: :ok
  defp ignore_token(token_fun, request), do: token_fun.(request)

  #
  # 入力の終わりの「"\u12"」のように、閉じる引用符でエスケープが切れていれば、エラーにする
  #
  # yamerl 0.10.0は、必要な数の文字が残っていなければ、引用符があっても、文字列の途中で入力が
  # 終わったとみなす。エスケープの続きを待っているときだけ、「\」の次の文字が残っている
  #
  defp check_cut_escape({_, _, _, _, _, :unexpected_eos, _, _}, parser) do
    with [char | rest] when char in ~c"xuU" <- unread_chars(parser),
         true <- ?" in rest do
      [line: line, column: col] = get_parser_pos(parser)
      raise_escape_error({line, col - 1})
    end
  end

  defp check_cut_escape(_error, _parser), do: :ok

  defp raise_escape_error({line, col}),
    do: raise(Exyaml.ParseError, message: "Invalid escaped character", line: line, col: col)

  #
  # 値の後に、区切りなしで別の値がある場合のエラーを、yamerlの内部の名前を使わない文に変える
  #
  # 「{」や「[」の中なら、「,」を忘れた可能性が高い。「{a: 1, "c" ? b}」では、yamerlは「"c"」を、
  # 前に「,」があっても「1」に続く値とみなすが、「,」がないのは「?」の前
  #
  defp explain_adjacent_value(
         {type, severity, _message, line, col, :unexpected_token, token, extra},
         parser,
         data,
         last?
       ) do
    message = "Unexpected value after another value"

    {message, line, col, token} =
      if open_flows(parser, data, last?) > 0 do
        case key_after(parser, data, last?, {line, col}) do
          {line, col} -> {missing_comma_message("?"), line, col, :undefined}
          nil -> {message <> ~s(, a "," may be missing), line, col, token}
        end
      else
        {message, line, col, token}
      end

    {type, severity, message, line, col, :unexpected_token, token, extra}
  end

  defp explain_adjacent_value(error, _parser, _data, _last?), do: error

  # エラーになるまでに始まった、まだ閉じていない「{」と「[」の数
  #
  # yamerlは、キーかもしれない間はトークンをためておくので、エラーの時点のパーサーの状態は使えない
  # エラーになると、受け取ったトークンから作った状態は失われるため、数だけを別に残す
  defp open_flows(parser, data, last?) do
    count = :counters.new(1, [])
    :counters.put(count, 1, length(get_flows(parser)))

    read_tokens(parser, data, last?, fn
      {:yamerl_collection_start, _line, _col, _tag, :flow, _kind} -> :counters.add(count, 1, 1)
      {:yamerl_collection_end, _line, _col, :flow, _kind} -> :counters.sub(count, 1, 1)
      _token -> :ok
    end)

    :counters.get(count, 1)
  end

  #
  # 「{"a" ? b}」の「?」の位置
  #
  # yamerlは「"a"」をキーとみなさず、キーの印のない値をマップに入れようとして、例外になる
  #
  defp find_second_key(parser, data, last?),
    do: read_tokens(parser, data, last?, find_second_key(get_flows(parser), false))

  defp find_second_key(flows, after_value?) do
    fn
      {:yamerl_mapping_key, line, col} when after_value? and hd(flows) == nil ->
        throw({:second_key, line, col})

      token ->
        {:ok, find_second_key(track_flow(token, flows), value_end?(token))}
    end
  end

  #
  # startから始まる値のすぐ後に「? 」があれば、その位置
  #
  # 値のトークンは、エラーの直前には、まだ渡されずに並んでいる。「?」は、その次に並んでいるか、
  # 次に処理する文字になっている
  #
  defp key_after(parser, data, last?, start) do
    parser = feed_until_error(parser, if(last?, do: data, else: data <> @flush))

    parser
    |> yamerl_parser(:tokens)
    |> Enum.reverse()
    |> Enum.drop_while(&(token_position(&1) != start))
    |> skip_value(0)
    |> case do
      # 「"c": 2」の「:」の前に補われた、空のキーの印
      [{:yamerl_mapping_key, line, col}, {:yamerl_mapping_value, line, col} | _] ->
        nil

      [{:yamerl_mapping_key, line, col} | _] ->
        {line, col}

      [] ->
        if key_sign?(unread_chars(parser)),
          do: {yamerl_parser(parser, :line), yamerl_parser(parser, :col)}

      _ ->
        nil
    end
  end

  # 最初の値を除いた、残りのトークン。値がなければnil
  defp skip_value([token | rest], depth) do
    depth =
      case elem(token, 0) do
        :yamerl_collection_start -> depth + 1
        :yamerl_collection_end -> depth - 1
        _ -> depth
      end

    if depth == 0, do: rest, else: skip_value(rest, depth)
  end

  defp skip_value([], _depth), do: nil

  defp key_sign?([??]), do: true
  defp key_sign?([??, next | _]), do: next in ~c" \t\r\n,[]{}"
  defp key_sign?(_chars), do: false

  # エラーになる直前のパーサー
  defp feed_until_error(parser, data) do
    data
    |> String.codepoints()
    |> Enum.reduce_while(yamerl_parser(parser, token_fun: fn _token -> :ok end), fn char,
                                                                                    parser ->
      try do
        {:continue, new_parser} = next_chunk(parser, char, false)
        {:cont, new_parser}
      catch
        _kind, _error -> {:halt, parser}
      end
    end)
  end

  # 値を作らずに、もう一度読ませて、トークンをtoken_funに渡す
  defp read_tokens(parser, data, last?, token_fun) do
    data = if last?, do: data, else: data <> @flush
    next_chunk(yamerl_parser(parser, token_fun: token_fun), data, last?)
    nil
  rescue
    _error -> nil
  catch
    {:second_key, line, col} -> {line, col}
    {:yamerl_exception, _errors} -> nil
  end

  defp get_flows(parser), do: yamerl_parser(parser, :token_fun).(:get_flows)

  # yamerlの中で例外になる入力を1文字ずつ与え、その直前のパーサーを返す
  # 入力の終わりで処理される文字が残っていることもあるため、改行を続ける
  defp feed_until_crash(parser, data) do
    Enum.reduce_while(String.codepoints(data <> @flush), parser, fn char, parser ->
      try do
        {:continue, new_parser} = next_chunk(parser, char, false)
        {:cont, new_parser}
      rescue
        _error in [ArgumentError, ErlangError, FunctionClauseError] -> {:halt, parser}
      catch
        {:yamerl_exception, errors} -> errors |> first_error() |> raise_parse_error()
      end
    end)
  end

  #
  # yamerlのエラーのうち、最初に見つかったもの
  #
  # 警告や複数のエラーが含まれることがあり、後で見つかったものほど前に並んでいる
  # 後のエラーは前のエラーの影響で起きることがあるため、最初に見つかったエラーを示す
  #
  defp first_error(errors) do
    errors
    |> Enum.filter(&match?({:yamerl_parsing_error, :error, _, _, _, _, _, _}, &1))
    |> List.last()
  end

  defp original_line(line) when is_float(line), do: round(line / @anchor_line_scale)
  defp original_line(line), do: line

  defp raise_parse_error({:yamerl_parsing_error, :error, emesg, _, _, _, _, _} = error) do
    {line, col} = error_position(error)
    raise Exyaml.ParseError, message: emesg, line: line, col: col
  end

  # エラーの位置。多くは、誤りのある値やタグの始まりを示す
  #
  # 文字列の中の誤りなら、始まりではなく、誤りのある場所を示す
  # 引用符が閉じていない場合は、入力の終わりより分かりやすいので、始まりを示す
  defp error_position({:yamerl_parsing_error, :error, _emesg, line, col, err, tok, _extra}) do
    [line: line, column: col] =
      if tok == :undefined or err in @errors_in_text,
        do: [line: line, column: col],
        else: :yamerl_constr.get_pres_details(tok)

    # move_anchor/2で小さくした行番号を元に戻す
    {original_line(line), col}
  end

  #
  # 解析処理を終了し、解析結果と、next_lineの行から始める新しいパーサを返す
  # keep_directives?なら、それまでのディレクティブを、新しいパーサーに引き継ぐ
  #
  defp parser_restart(parser, last_data, next_line, keep_directives?) do
    {doc, {copies, directives}} = parser_next(parser, last_data, nil)
    directives = if keep_directives?, do: directives
    {doc, parser |> get_parser_source() |> new_parser(copies, next_line, directives)}
  end

  defp get_parser_source(parser), do: yamerl_parser(parser, :source)
  # まだ処理していない入力（文字に変換する前と後）
  defp get_parser_raw_data(parser), do: yamerl_parser(parser, :raw_data)
  defp get_parser_chars(parser), do: yamerl_parser(parser, :chars)

  defp unread_chars(parser),
    do: get_parser_chars(parser) ++ :binary.bin_to_list(get_parser_raw_data(parser))

  # 解析中のコレクションと、それを囲むコレクション（内側から順に）
  defp get_parser_collection(parser), do: yamerl_parser(parser, :cur_coll)
  defp get_parser_parents(parser), do: yamerl_parser(parser, :parent_colls)
  # 解析中のコレクションが、フロー形式（「{」や「[」）かどうか
  defp in_flow_collection?(parser), do: match?(fcoll(), get_parser_collection(parser))

  # 最後の値の位置から、その後に「:」が必要かどうか。「?」の次の行の、字下げのない「b」など
  defp key_required?(parser),
    do: match?([impl_key(required: true) | _], yamerl_parser(parser, :ik_stack))

  defp get_parser_token(parser), do: yamerl_parser(parser, :last_token)

  defp get_parser_pos(parser),
    do: [line: yamerl_parser(parser, :line), column: yamerl_parser(parser, :col)]

  defp node_to_term({:yamerl_str, :yamerl_node_str, _tag, pos, str}, _keys) do
    to_string(str)
  rescue
    # yamerl 0.10.0は、「\U00110000」のように、Unicodeにない文字のエスケープも受け入れる
    UnicodeConversionError -> throw({:bad_escape, {pos[:line], pos[:column]}})
  end

  defp node_to_term({:yamerl_int, :yamerl_node_int, _tag, _pos, int}, _keys), do: int
  defp node_to_term({:yamerl_float, :yamerl_node_float, _tag, _pos, float}, _keys), do: float
  defp node_to_term({:yamerl_null, :yamerl_node_null, _tag, _pos}, _keys), do: nil
  defp node_to_term({:yamerl_bool, :yamerl_node_bool, _tag, _pos, bool}, _keys), do: bool
  defp node_to_term({:yamerl_binary, :yamerl_node_binary, _tag, _pos, bin}, _keys), do: bin

  defp node_to_term({:exyaml_timestamp, Exyaml.Timestamp, _tag, _pos, value}, _keys), do: value

  defp node_to_term({:exyaml_set, Exyaml.SetNode, _tag, _pos, items}, keys),
    do: MapSet.new(items, &node_to_term(&1, keys))

  defp node_to_term({:exyaml_omap, Exyaml.OmapNode, _tag, _pos, pairs}, keys),
    do: pairs |> pairs_to_terms(keys) |> convert_keys(keys)

  defp node_to_term({:yamerl_seq, :yamerl_node_seq, _tag, _pos, seq, _count}, keys),
    do: Enum.map(seq, &node_to_term(&1, keys))

  defp node_to_term({:yamerl_map, :yamerl_node_map, _tag, _pos, pairs}, keys),
    do: pairs |> pairs_to_terms(keys) |> convert_keys(keys) |> Map.new()

  defp pairs_to_terms(pairs, keys),
    do: Enum.map(pairs, fn {key, val} -> {node_to_term(key, keys), node_to_term(val, keys)} end)

  #
  # 文字列のキーを、既にあるアトムに変換する
  #
  # 外部のYAMLからアトムを作らないように、アトムがないキーが1つでもあれば、すべて文字列のままにする
  #
  defp convert_keys(pairs, :strings), do: pairs

  defp convert_keys(pairs, :existing_atoms) do
    Enum.map(pairs, fn {key, val} -> {existing_atom(key), val} end)
  catch
    :no_atom -> pairs
  end

  defp existing_atom(key) when key in @no_atom_keys, do: throw(:no_atom)

  defp existing_atom(key) when is_binary(key) do
    String.to_existing_atom(key)
  rescue
    ArgumentError -> throw(:no_atom)
  end

  defp existing_atom(key), do: key
end
