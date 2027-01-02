# Changelog

This file lists the changes that matter to users of Exyaml. While the version is
0.x, a minor release may contain incompatible changes.

## 0.10.1 (2027-01-02)

### Fixed

- The error for a value directly after another value, such as after a missing comma, no longer shows
  internal names such as `"yamerl_scalar" token`. Inside a flow collection, as in
  `"{\"a\": \"1\" \"b\": 2}"`, the message is now
  `Unexpected value after another value, a "," may be missing`, and elsewhere, as in `k: "a" "b"`,
  `Unexpected value after another value`. If the comma is missing before a `? ` in a
  `{...}`, as in `"{\"a\" ? b}"` and `"{a: 1, \"b\" ? c}"`, the message is now
  `Unexpected "?", a "," may be missing`, with the position of the `?`. The same input raises
  `Exyaml.ParseError` as before. ([#134](https://github.com/khattori/exyaml/issues/134))

## 0.10.0 (2027-01-02)

### Incompatible changes

- A missing comma before a `:` or a `? ` in a flow collection raises `Exyaml.ParseError`. Before, such
  input, which is not valid, was loaded with other values than intended:

  | Input | Before |
  |---|---|
  | `"{foo: 1\n bar: 2}"` | `%{"foo" => "1 bar", nil => 2}` |
  | `"{a: 1 : 2}"` | `%{"a" => 1, nil => 2}` |
  | `"{a: ? b}"` | `%{"a" => nil, "b" => nil}` |

  Add the comma, or add quotes if the `:` belongs to the text. An empty key after a comma, as in
  `{a: 1, : 2}`, is still loaded. ([#129](https://github.com/khattori/exyaml/issues/129))
- In a flow collection, text without quotes that starts with `:` is loaded as text also after a
  comma that follows a quote, `]` or `}`, or a pair in a list. Before, the `:` was taken for the
  end of an empty key:

  | Input | Before | Now |
  |---|---|---|
  | `["q", :x]` | `["q", %{nil => "x"}]` | `["q", ":x"]` |
  | `{a: "q", :x: b}` | `%{"a" => "q", nil => "b"}` | `%{"a" => "q", ":x" => "b"}` |
  | `[a: 1, :x]` | `[%{"a" => 1}, %{nil => "x"}]` | `[%{"a" => 1}, ":x"]` |

  To use the `:` as an indicator, add a space after it. Input that is not valid with such text,
  such as `"[\"q\", :x\n  y: 1]"`, now raises `Exyaml.ParseError`, as it does with other text.
  ([#130](https://github.com/khattori/exyaml/issues/130))

### Fixed

- A key without a value after `? ` can be in a list. `"[? a, b]"` raised `Exyaml.ParseError`, and is
  now loaded as `[%{"a" => nil}, "b"]`. ([#116](https://github.com/khattori/exyaml/issues/116))
- There can be tags inside a flow collection on the line after its tag, as in
  `"k: !!map\n  {a: !!str b}"`, and inside a key after an empty value with a tag, as in
  `"k: {a: !!str , [!!str b]: 1}"`. A key can also have a line break between its anchor and its
  tag after such a value. These forms raised `Exyaml.ParseError` for multiple tags. For some
  invalid input with tags, the error now names another mistake or position. An invalid empty
  entry is ignored in some of these forms, such as `"!!seq\n[!!str a,\n, b]"`, as it already was
  in `"!!seq\n[a,, b]"`.
  Like other flow collections on the line after their key, such a collection is slow to load if it
  is large. Start it on the same line as the key or `---`, as in `k: !!map {a: !!str b}`. See
  [Known limitations](guides/limitations.md#large-flow-collections-are-slow-to-load).
  ([#116](https://github.com/khattori/exyaml/issues/116))

## 0.9.0 (2027-01-01)

### Incompatible changes

- `Exyaml.dump("/dev/stdout", data)` adds to the earlier output if the standard output is
  redirected to a file. Before, it replaced the whole file. For example, only the last of
  several calls was kept. The same applies to `dump_all`, and to `/dev/stderr`. If the disk is
  full, the output can be incomplete, and the error is an `ErlangError` or an `ArgumentError`.
  To replace a file, give its own path. ([#29](https://github.com/khattori/exyaml/issues/29))
- A list or a mapping after `!!null`, which is not valid, raises `Exyaml.ParseError` also if the
  input ends directly after a last line with only `-` or `?`. Before, `"a: !!null\n  -"` was loaded
  as `%{"a" => nil}`, but the same input with a line break at the end already raised an error.
  Remove the tag or the last line. ([#50](https://github.com/khattori/exyaml/issues/50))
- A `%TAG` or `%YAML` directive after `---` or the content of a document, without a `...` line
  before it, raises `Exyaml.ParseError` also in the cases where it was loaded as text. For example,
  `"a: 'x'\n%TAG !e! tag:e,2000:\n---\nb"` was loaded as
  `[%{"%TAG !e! tag:e,2000" => nil, "a" => "x"}, "b"]`. Add a `...` line before the directive. If
  it is text that starts with `%TAG ` or `%YAML `, add quotes. Such a line is still loaded as text
  if it continues text from the line before, or inside `[...]` or `{...}`. Other text that starts
  with `%` is [still loaded without quotes](guides/limitations.md).
  ([#107](https://github.com/khattori/exyaml/issues/107))
- Text without quotes that starts with `:` and a bracket or a comma, such as `:[b]`, is loaded as
  text also in the cases where the `:` was taken for the end of an empty key. For example,
  `"a:\n  :[b]"` was loaded as `%{"a" => %{nil => ["b"]}}`, and is now `%{"a" => ":[b]"}`.
  After a `? ` key, `"? a\n:{b: 1}"` was loaded as `%{"a" => %{"b" => 1}}`, and is now
  `%{"a" => nil, ":{b" => "1}"}`. To use the `:` as an indicator, add a space after it.

  Some input that is not valid with such text was loaded before, and now raises
  `Exyaml.ParseError`, as it does with other text:

  - a key or a `: ` follows on the next line, as in `"a:\n  :[b]\n  c: 1"`
  - the brackets are closed on a later line, as in `"a: 1\n:{b: 1,\n  c: 2}"`
  - the text has a tag for a collection, as in `"a: !!map\n  :[b]"`
  - the text has two anchors or two tags, as in `"a: &x\n  &y :[b]"`

  Where a key is required, a line that cannot be text by itself, such as the second line of
  `"a: 1\n:[b]"` or `"? a\n:{b: 1, c: 2}"`, is still loaded as before.
  ([#76](https://github.com/khattori/exyaml/issues/76))

### Fixed

- `load`, `load_all`, `loads` and `loads_all` no longer run forever if the input ends directly after
  the `:` of a pair that follows an empty value in an unfinished list, as in `"k: [{a}, b:"`. Such
  input raises `Exyaml.ParseError`. All earlier versions are affected, so update if you load YAML
  from sources that you do not trust. ([#116](https://github.com/khattori/exyaml/issues/116))
- A pair without braces can follow an empty value in a list that does not start its line. For
  example, `k: [{a}, b: 1]` and `k: [&x , b: 1]` are loaded. Before, they raised
  `Exyaml.ParseError`. A very long line with a value after an empty value, such as `{a}`, takes two
  to three times as long to load as before. ([#116](https://github.com/khattori/exyaml/issues/116))
- Dumping to `/dev/stdout` or `/dev/stderr` no longer deletes the earlier output, or the old
  content with `>>`, if it is redirected to a file.
  ([#29](https://github.com/khattori/exyaml/issues/29))
- The documentation of `load`, `load_all`, `dump` and `dump_all` says that a file that is given as a
  device must have been opened with `:utf8`. The functions have not changed.
  ([#34](https://github.com/khattori/exyaml/issues/34))
- The documentation and the type specifications of `load_all` and `loads_all` say that they return a
  list after reading the whole input. The documentation of `loads_all` said that it returns a stream.
  The functions have not changed. ([#33](https://github.com/khattori/exyaml/issues/33))
- Text without quotes can start with `:` and a bracket or a comma. `"a: :[b]"` raised
  `Exyaml.ParseError`, and is now loaded as `%{"a" => ":[b]"}`.
  ([#76](https://github.com/khattori/exyaml/issues/76))
- A key that starts with `-`, such as `-l` or `-1`, can follow a list at the same depth.
  `"k:\n- a\n-l: 1"` raised `Exyaml.ParseError`.
  ([#83](https://github.com/khattori/exyaml/issues/83))
- `loads` and `loads_all` are faster for texts of more than about 370 KB that contain long lines,
  with hundreds of items in a line. A single line of more than about 370 KB is not faster.
- A flow collection with an empty value, such as `{a}` or `[a: ]`, can be on the line after `key:`,
  or after `: `, also if another key of the same mapping follows. `"k:\n  {a}\nl: 1"` raised
  `Exyaml.ParseError`. ([#82](https://github.com/khattori/exyaml/issues/82))
- In a flow mapping on the same line as its key, a key with a tag can follow an empty value with a
  tag. `"k: {a: !!str , !!str b: 1}"` raised `Exyaml.ParseError`.
  ([#82](https://github.com/khattori/exyaml/issues/82))
- Errors that were shown as `Invalid character found` without an invalid character now have a
  message that names the cause, and the position. For example, `"a: !!bool x"` raises
  `Invalid boolean: line 1, col 11`, and `"a: {b"` raises
  `Unfinished flow collection: line 1, col 6`. The message also changes for invalid `!!null`
  values, some invalid `!!float` values, a `%TAG` line without a prefix, an unknown alias directly
  after another value, and a `:` without a key on the same line, such as `": a"`, which is valid
  YAML but [not supported](guides/limitations.md). If the cause is not known, as in
  `"{\"c\" ? d}"`, the message is `Unexpected or unsupported text` with only the line. ([#50](https://github.com/khattori/exyaml/issues/50))
- Errors for an escape of a character that does not exist, such as `\U00110000` or `\uDC00`, show the
  position of the escape instead of the start of the text. `"a: \"x\n  \\uDC00\""` raises
  `Invalid escaped character: line 2, col 3` instead of `line 1, col 4`.
  ([#113](https://github.com/khattori/exyaml/issues/113))
- An escape that is cut off by the closing quote near the end of the input, as in `"\u12"`, raises
  `Invalid escaped character` with the position of the escape, instead of
  `Unexpected end-of-stream while parsing flow scalar`.
  ([#113](https://github.com/khattori/exyaml/issues/113))
- `Invalid character found` shows the column, and no longer the line before the invalid character
  in some cases. ([#50](https://github.com/khattori/exyaml/issues/50))
- Errors in text that spans several lines show the position of the error instead of the start of
  the text. For example, `"a: |\n  x\n y"` raises
  `Invalid block scalar indentation: line 3, col 2` instead of `line 1, col 4`. This applies to
  wrong indentation or an invalid character after `|` or `>`, and to an invalid surrogate pair such
  as `\uD800x` in double quotes. Text without a closing quote still shows the position of the
  opening quote.
  ([#51](https://github.com/khattori/exyaml/issues/51))

## 0.8.0 (2027-01-01)

### Incompatible changes

- An empty key that starts with `?` is no longer lost if an ordinary key follows, as
  described under "Fixed".
  An anchor or tag of the empty key is no longer applied to the next key. For example, `*x`
  in `"? &x\nb: 1\nc: *x"` is now `nil` instead of `"b"`, and `"? !!seq\n[b]: 1"` raises
  `Exyaml.ParseError`, because an empty value is not a sequence.
  ([#57](https://github.com/khattori/exyaml/issues/57))
- A `:` directly after `? ` on the same line, such as `"? : 1\n: 2"`, raises
  `Exyaml.ParseError` instead of returning a wrong result. In YAML, the key is the mapping
  `{null: 1}`, but the result was `%{nil => 2}`, without the `1`. Write the key as `{: 1}` or
  `null: 1` instead. Version 0.2.1 or earlier wrote this form for a map with the key `nil`
  inside a key, and no version could load it correctly.
  ([#71](https://github.com/khattori/exyaml/issues/71))
- An alias of an anchor on an empty value has another value than before, as described under
  "Fixed". ([#74](https://github.com/khattori/exyaml/issues/74))
- Some inputs that raised `ArgumentError` now raise `Exyaml.ParseError` with the position:
  an alias without an anchor whose name has characters outside Latin-1, such as `"a: *日本"`,
  an alias at a wrong position, such as `"a: &x 1\n*x\nk: 2"`, and a key after a flow
  collection with an empty value, such as `"{a}\nb: 1"`. Code that rescues `ArgumentError`
  for them has to rescue `Exyaml.ParseError`.
  ([#49](https://github.com/khattori/exyaml/issues/49))
- Invalid escapes in double-quoted text that raised `ErlangError`, such as `"\x0x"`, or
  `UnicodeConversionError`, such as `"\U00110000"`, now raise `Exyaml.ParseError` with the
  position. Escapes that are loaded as text, such as `"\q"`, do not change.
  ([#42](https://github.com/khattori/exyaml/issues/42))
- The result changes for some documents that have a line with only spaces and tabs, or a
  comment after them, as described under "Fixed". `load_all` and `loads_all` also no longer
  return an additional `nil` for such a line outside a document, for example after `...`.
  ([#87](https://github.com/khattori/exyaml/issues/87))
- An alias directly before or after another value, which is not valid YAML, raises
  `Exyaml.ParseError`, as described under "Fixed". If a comma or a line break with `-` is
  missing, add it. ([#89](https://github.com/khattori/exyaml/issues/89))
- A tag or an anchor after a value or before an alias, which is not valid YAML, raises
  `Exyaml.ParseError`, as described under "Fixed". Write tags and anchors before the value, and
  remove them before an alias. ([#94](https://github.com/khattori/exyaml/issues/94))
- The result changes for values after a tab at the start of a line or after `-`, `?` or `:`, as
  described under "Fixed". ([#80](https://github.com/khattori/exyaml/issues/80))
- Tabs that are used as indentation, which is not valid YAML, raise `Exyaml.ParseError`, as
  described under "Fixed". This includes inputs that were loaded as intended, such as
  `"-\ta: 1"`, `"a:\n \tb: 1"` and `"a: x\n\ty"`. Use spaces instead.
  ([#92](https://github.com/khattori/exyaml/issues/92))
- A key without `? ` that spans several lines, which is not valid YAML except inside `{...}`,
  raises `Exyaml.ParseError`, as described under "Fixed". If the key is intended, start it with
  `? `, as in `"? name\n  age\n: 3"`, or write it on one line.
  ([#100](https://github.com/khattori/exyaml/issues/100))
- A value that is not indented more than its key, which is not valid YAML, raises
  `Exyaml.ParseError`, as described under "Fixed". This includes inputs that were loaded as
  intended, such as `"a:\n[1]\nc: 1"`. Indent the value. A tag or an anchor before
  the value, as in `"a:\n!!map\n  b: 1"`, must also be indented or be on the line of the key.
  The same applies to a value on the line after `-` or `?`, as in `"k:\n  -\n  b\nc: 1"`.
  Lists with `- ` and text with `|` or `>` can still start at the same column as the key.
  ([#102](https://github.com/khattori/exyaml/issues/102))
- Content after a directive such as `%YAML 1.2` without a `---` line between them, which is not
  valid YAML, raises `Exyaml.ParseError`. This includes inputs that were loaded as intended, such
  as `"%YAML 1.2\na: 1"`. Add a `---` line after the directives. Code that rescues
  `FunctionClauseError` for `%YAML 1.1` has to rescue `Exyaml.ParseError`.
  ([#48](https://github.com/khattori/exyaml/issues/48))
- `%TAG` and `%YAML` lines before `---` are no longer ignored, as described under "Fixed". If
  `%TAG` declares `!!` with another prefix than `tag:yaml.org,2002:`, tags such as `!!str` raise
  `Exyaml.ParseError`, because Exyaml does not know them. A document after a `%YAML` line whose
  major version is not 1, such as `%YAML 2.0`, also raises `Exyaml.ParseError`. Remove such lines
  if the document does not need them. ([#86](https://github.com/khattori/exyaml/issues/86))
- A number with more than 100 consecutive digits, not counting zeros at its start, raises
  `Exyaml.ParseError` in the version after `%YAML` or as the indentation indicator after `|` or
  `>`. Such an indentation indicator is not valid YAML, but was accepted if the text was empty.

### Fixed

- A key that starts with `?` and has no value can be followed by an ordinary key of the same
  mapping. For example, `"? a\nb: 1"` is loaded as `%{"a" => nil, "b" => 1}` instead of
  raising an error. If the first key is empty, as in `"?\nb: 1"`, the result is
  `%{nil => nil, "b" => 1}` instead of `%{"b" => 1}`.
  ([#57](https://github.com/khattori/exyaml/issues/57))
- An anchor on an empty value belongs to that value, not to the next string, number or other
  scalar. For example, `"a: &x\nb: *x"` is loaded as `%{"a" => nil, "b" => nil}` instead of
  `%{"a" => nil, "b" => "b"}`, and `"- &x\n- *x"` as `[nil, nil]` instead of raising an error.
  This also applies to an anchor after a tag, such as `!!str &x`.
  ([#74](https://github.com/khattori/exyaml/issues/74))
- A nested list or mapping that ends with an empty value can be followed by a key of an outer
  mapping in more cases. For example, `"k:\n  - !!str\nl: 1"` is loaded as
  `%{"k" => [""], "l" => 1}`, and `"k:\n  - {a}\nl: 1"` as
  `%{"k" => [%{"a" => nil}], "l" => 1}`, instead of raising `ArgumentError`. The same applies
  to a list with a pair that has no value, such as `[a: ]` instead of `{a}`.
  ([#78](https://github.com/khattori/exyaml/issues/78))
- A line that starts with a tag can follow a value with a tag. For example,
  `"a: !!str\n!!str b: 1"` is loaded as `%{"a" => "", "b" => 1}`, and `"a: !!map\n  !!str b: 1"`
  as `%{"a" => %{"b" => 1}}`, instead of raising an error about multiple tags. If such
  a document is invalid, the error may have another message and position.
  ([#79](https://github.com/khattori/exyaml/issues/79))
- An unknown directive whose name has characters outside Latin-1, such as `%日本`, is ignored
  like other unknown directives, instead of raising `ArgumentError`.
  ([#49](https://github.com/khattori/exyaml/issues/49))
- A line that has only spaces and tabs, or a comment after them, no longer affects the lines
  after it. For example, `"a:\n\t\n  b: 1"` is loaded as `%{"a" => %{"b" => 1}}` instead of
  `%{"a" => nil, " b" => 1}`, and `"a: 'x'\n\t\nb: 2"` is loaded instead of raising an error.
  Tabs in text, such as text after `|`, do not change. In or directly after text with `|` or
  `>`, such a line is not valid YAML if it has fewer spaces before the tab than the text, and
  always raises `Exyaml.ParseError` with the position. Before, `"a:\n  b: |\n    x\n\t\n  c: 1"`
  was loaded as `%{"a" => %{"b" => "x\n"}, " c" => 1}`.
  ([#87](https://github.com/khattori/exyaml/issues/87))
- An alias directly before or after another value, such as in `[*x *x]` or `- 'b' *x`, raises
  `Exyaml.ParseError` with the position. Before, only the last of these values was loaded in a
  list, so a missing comma could lose values.
  ([#89](https://github.com/khattori/exyaml/issues/89))
- A tag or an anchor after a value, such as in `- 'b' !!str`, or before an alias, such as in
  `- !!str *x`, raises `Exyaml.ParseError` with the position. Before, it was applied to the next
  value: `"- 'b' !!str\n- 1"` was loaded as `["b", "1"]`.
  ([#94](https://github.com/khattori/exyaml/issues/94))
- A tab at the start of a line, or after `-`, `?` or `:`, is no longer taken as the start of
  text without quotes. For example, `"-\t'a'"` is loaded as `["a"]` instead of `["'a'"]`,
  `"-\t[a]"` as `[["a"]]` instead of `["[a]"]`, and `"\t{\"a\": 1}"` as `%{"a" => 1}` instead of
  raising an error. This also applies to values with an anchor, a tag, `|` or `>`, to comments,
  and to values on the next line.
  ([#80](https://github.com/khattori/exyaml/issues/80))
- A tab that is used as indentation raises `Exyaml.ParseError` with the position of the tab.
  This is the case if a key or a nested list follows the tab, or if the line has too few spaces
  before the tab. Before, some of these inputs were loaded with a wrong result: `"a:\n\tb: 1"`
  as `%{"a" => nil, "b" => 1}`, `"- x\n\t- y"` as `["x - y"]`, and `"-\t- a"` as `["- a"]`.
  Tabs are still allowed inside `[...]`, `{...}` and text with quotes, and in lines that have
  only spaces and tabs, or a comment after them. For such lines in or directly after text with
  `|` or `>`, see the entry above about [#87](https://github.com/khattori/exyaml/issues/87).
  ([#92](https://github.com/khattori/exyaml/issues/92))
- A key without `? ` that spans several lines raises `Exyaml.ParseError` with the position where
  the key starts. Before, a missing `:` could go unnoticed: `"name\nage: 3"` was loaded as
  `%{"name age" => 3}`. This also applies to keys in quotes, to `[...]` and `{...}` as keys, and
  to pairs inside `[...]`, such as `"[a\n b: 1]"`. In such a pair, a tag or an anchor is a part
  of the key, so `"[&x\n a: 1]"` also raises an error. Keys inside `{...}` can still span several
  lines. ([#100](https://github.com/khattori/exyaml/issues/100))
- A value that is not indented more than its key raises `Exyaml.ParseError` with the position of
  the value, also if another key follows. Before, a missing `:` could go unnoticed:
  `"a:\nb\nc: 1"` was loaded as `%{"a" => "b", "c" => 1}`.
  ([#102](https://github.com/khattori/exyaml/issues/102))
- A number or boolean after `%YAML 1.1` without a `---` line, as in `"%YAML 1.1\na: 1"`, raises
  `Exyaml.ParseError` with the position of the content instead of `FunctionClauseError`.
  ([#48](https://github.com/khattori/exyaml/issues/48))
- A document that starts with a byte order mark and a directive is loaded correctly also after a
  line such as `... # end`. Before, the directive was loaded as text.
  ([#48](https://github.com/khattori/exyaml/issues/48))
- Tag handles that `%TAG` declares can be used in the document after the next `---` line. For
  example, `"%TAG !e! tag:yaml.org,2002:\n---\na: !e!str 1"` is loaded as `%{"a" => "1"}`
  instead of raising an error.
  ([#86](https://github.com/khattori/exyaml/issues/86))
- A document with an unsupported version, such as `"%YAML 2.0\n---\na"`, raises
  `Exyaml.ParseError`. Before, the version was ignored. Every version 1.x is still loaded
  like version 1.2. ([#86](https://github.com/khattori/exyaml/issues/86))
- Integers with many digits are loaded faster. Only the maximum size of integers in Erlang limits
  the number of digits. A larger integer raises `Exyaml.ParseError` with its position.

## 0.7.0 (2026-12-31)

### Incompatible changes

- The atoms `:"+inf"`, `:"-inf"` and `:nan` are dumped as `.inf`, `-.inf` and `.nan`, also
  as keys and in sets, instead of `+inf`, `-inf` and `nan`. If you use one of them as an
  ordinary name, such as `%{nan: 1}`, it is no longer loaded as a string. Use a string
  instead, such as `%{"nan" => 1}`.
  ([#32](https://github.com/khattori/exyaml/issues/32))
- Structs that are not supported always raise `ArgumentError` when they are dumped. Before,
  most of them raised `FunctionClauseError` or `Protocol.UndefinedError`, but some ranges,
  streams and other enumerable structs were dumped as something else, as described under
  "Fixed". Streams that are functions, such as those from `Stream.cycle/1`, still raise
  `FunctionClauseError`.

  This also affects enumerable structs with two-element tuples that were dumped as a
  correct map, such as ordered maps from other libraries. Convert them first, either with
  `Map.new/1`, which may change the order of the keys, or with `Enum.to_list/1`, which
  keeps the order, but is dumped as an ordered map (`!!omap`).
  ([#37](https://github.com/khattori/exyaml/issues/37))
- The line in `Exyaml.ParseError`, also in the field `line`, has another value in some cases,
  as described under "Fixed".
  ([#11](https://github.com/khattori/exyaml/issues/11))
- A block mapping that starts with `? ` directly after `? `, such as `"? ? a\n  : 1"`, raises
  `Exyaml.ParseError`. Before, it was loaded with the key and the value mixed up.
  Write the inner mapping in flow style, such as `? {a: 1}`. Invalid YAML with a `? ` that is
  indented too much after another key, such as `"? [a]\n  ? b"`, raises the error, too.
  ([#58](https://github.com/khattori/exyaml/issues/58))

### Fixed

- `.inf`, `-.inf` and `.nan` stay the same if they are loaded and dumped again. Before, they
  became strings.
  ([#32](https://github.com/khattori/exyaml/issues/32))
- Empty ranges, streams and other enumerable structs are no longer dumped as an empty value,
  and those with only two-element tuples no longer as a map, which could have duplicate
  keys. They raise an error instead.
  ([#37](https://github.com/khattori/exyaml/issues/37))
- The line in `Exyaml.ParseError` is counted from the start of the input. Before, the count
  started again at each line with `---` and after each line with `...`, so it was wrong in
  later documents, and also in the first one after a comment or directive before `---`.
  ([#11](https://github.com/khattori/exyaml/issues/11))

## 0.6.0 (2026-12-30)

### Incompatible changes

- Unquoted `+`, `0x` and `0o`, also with a sign as in `-0x`, are loaded as strings instead
  of 0. So is `-` inside `{}` or `[]`, as in `{phone: -}`, or as a key, as in `-: 1`. With
  the tag `!!int`, such text and empty text raise `Exyaml.ParseError`.
  ([#41](https://github.com/khattori/exyaml/issues/41))
- If the input ends with `-` as an entry of a sequence, the result no longer depends on a
  line break after it. For example, `"- a\n-"` is loaded as `["a", nil]` instead of raising
  an error, `"-"` as `[nil]` instead of 0, and `"a: -"` raises `Exyaml.ParseError`.
  ([#41](https://github.com/khattori/exyaml/issues/41))
- The same applies to `?` as the start of a mapping key. For example, `"- ?"` is loaded as
  `[%{nil => nil}]` instead of `["?"]`, and `"a: ?"` raises `Exyaml.ParseError`.
  ([#63](https://github.com/khattori/exyaml/issues/63))
- Aliases of collections in flow style, and of anchor names that are used again inside a
  collection with the same name, have another value, as described under "Fixed".
  A collection that contains an alias of itself, such as `&x [1, *x]`, raises
  `Exyaml.ParseError`.
  ([#40](https://github.com/khattori/exyaml/issues/40))
- The number of values that aliases can copy is limited. `Exyaml.ParseError` is raised
  beyond 1,000,000 values plus one for each byte read so far. See
  [Known limitations](guides/limitations.md#aliases-can-copy-a-limited-number-of-values).

### Fixed

- If an anchor name is used again inside a collection with the same anchor name, later
  aliases have the value of the inner anchor, which is the last one. For example, `b` in
  `"a: &x [&x 1, 2]\nb: *x"` is 1.
  ([#40](https://github.com/khattori/exyaml/issues/40))
- An alias of a collection in flow style has the value of the whole collection. For
  example, `b` in `"a: &x {id: 1}\nb: *x"` is `%{"id" => 1}` instead of `"id"`.
  ([#40](https://github.com/khattori/exyaml/issues/40))

## 0.5.0 (2026-12-30)

### Incompatible changes

- If a file cannot be opened, or the finished output cannot replace it, `dump/2` and
  `dump_all/2` raise `File.Error` instead of `MatchError`. They also do so if a
  temporary file for the output cannot be created, which raised a `MatchError` or a
  `RuntimeError` before.
  ([#46](https://github.com/khattori/exyaml/issues/46))
- Values in keyword lists that start on the line after the key are indented by two more
  spaces.
  For lists, only the indentation changes. For other values, the old output was wrong.
  ([#36](https://github.com/khattori/exyaml/issues/36))
- Sets, and maps with a very long key, are written on one line if they are elements of
  another set. The old output had the same meaning, but Exyaml cannot load it.
  ([#14](https://github.com/khattori/exyaml/issues/14))

### Added

- `load`, `load_all`, `loads` and `loads_all` support the option `:keys`. With
  `keys: :existing_atoms`, the keys of maps and ordered maps are loaded as atoms if these
  atoms already exist. The default is `:strings`, as before.
  ([#59](https://github.com/khattori/exyaml/issues/59))
- The tags `!!set` and `!!omap` can be loaded, so the output for `MapSet` structs and
  keyword lists can be loaded again. `!!set` becomes a `MapSet`, and `!!omap` a list of
  tuples, such as `[{"a", 1}]`. Atoms used as keys become strings, as in maps.
  ([#14](https://github.com/khattori/exyaml/issues/14))
- Other lists that contain only two-element tuples, such as `[{"a", 1}]`, can be dumped,
  too. The output for this list is the same as for the keyword list `[a: 1]`.
  ([#14](https://github.com/khattori/exyaml/issues/14))

### Fixed

- The error for a file that cannot be opened for dumping, for example because the
  directory does not exist, now tells which file it is.
  ([#46](https://github.com/khattori/exyaml/issues/46))
- `dump_all/2` reports an empty path before it processes the data.
  ([#46](https://github.com/khattori/exyaml/issues/46))
- The output for a keyword list is valid if a value is a map, a set, another keyword
  list, a multi-line string or a long binary, or if a key is a very long binary atom.
  ([#36](https://github.com/khattori/exyaml/issues/36))
- YAML such as `"a:\n  ? 1\nb: 2"`, where a key without a value is followed by a line with
  less indentation and another key, is loaded instead of raising an `ArgumentError`.
  ([#14](https://github.com/khattori/exyaml/issues/14))

## 0.4.0 (2026-12-30)

### Incompatible changes

- Dates and times are loaded differently. Code that expects a `NaiveDateTime` for a
  date with a time zone has to handle a `DateTime`, for example with
  `DateTime.to_naive/1`. Mind that the value is converted to UTC, so map keys that
  stand for the same time in different time zones become one key.
  ([#17](https://github.com/khattori/exyaml/issues/17))

  | YAML | 0.3.0 | Now |
  |---|---|---|
  | `2020-01-01T09:00:00Z` | `~N[2020-01-01 09:00:00]` | `~U[2020-01-01 09:00:00Z]` |
  | `2020-01-01T09:00:00+09:00` | `~N[2020-01-01 09:00:00]` | `~U[2020-01-01 00:00:00Z]` |
  | `2020-01-01 09:00:00.5` | `~N[2020-01-01 09:00:00]` | `~N[2020-01-01 09:00:00.5]` |
  | `09:00:00.5` | `"09:00:00.5"` | `~T[09:00:00.5]` |
  | `due 2020-01-01 at noon` | `~D[2020-01-01]` | `"due 2020-01-01 at noon"` |
  | `2020-02-30` | `MatchError` | `"2020-02-30"` |

- A `DateTime` that is not in UTC is dumped without the name of the time zone:
  `2020-01-01 09:00:00+09:00` instead of `2020-01-01 09:00:00+09:00 JST Asia/Tokyo`.
  Both notations are loaded as the same time in UTC, except that the result is a
  string if the year in UTC does not have four digits, or if the old notation has the
  abbreviation `LMT`, because it lacks the seconds of the offset. A few other historical
  offsets also have seconds, such as `AMT Europe/Amsterdam` in 1930. Their old notation
  is loaded with a time that is off by less than a minute. The output for UTC does not
  change.
  ([#17](https://github.com/khattori/exyaml/issues/17))
- Strings such as `"09:00:00.5"` are quoted, because they would be loaded as a time.
  ([#17](https://github.com/khattori/exyaml/issues/17))
- Exyaml no longer changes the `node_mods` setting of the `yamerl` application. Code
  that uses yamerl directly and relied on it for timestamps has to set it itself.
  ([#17](https://github.com/khattori/exyaml/issues/17))

- If the old content of a file is lost because copying the output over it fails,
  `File.CopyError` is raised instead of `MatchError`, and the temporary file with the
  output is not deleted. This concerns only files that cannot be replaced by renaming,
  as described under "Fixed".
  ([#23](https://github.com/khattori/exyaml/issues/23))
- If a file cannot be opened, `load/1` and `load_all/1` raise `File.Error`, which names
  the path and the reason, instead of `MatchError`.
  ([#35](https://github.com/khattori/exyaml/issues/35))
- Some syntax errors, such as the one in `"c: [1\nd: }"`, raise `Exyaml.ParseError`. They
  were thrown as `{:yamerl_exception, _}` before, so code that catches this value has to
  rescue the exception instead.
  ([#38](https://github.com/khattori/exyaml/issues/38))

### Added

- The documentation has guides for getting started, data types, files and errors, and
  known limitations.
- The public functions have type specifications, and the new type `t:Exyaml.value/0`
  describes the values that are loaded. Dialyzer may report new warnings in code that
  uses Exyaml.

### Fixed

- `dump/2` and `dump_all/2` no longer lose the old content when the disk is full and
  the output has to be copied over the file, for example because the path is a symbolic
  link. The space is reserved before the old content is changed. This is not possible
  for a file that cannot be read, and may not help on file systems that use new space
  for overwriting. In these cases, the output is left in a temporary file, which the
  error names.
  ([#23](https://github.com/khattori/exyaml/issues/23))
- If the path is a symbolic link to a file that does not exist yet, a failure no longer
  leaves an incomplete file.
  ([#23](https://github.com/khattori/exyaml/issues/23))
- When an existing file is replaced, the temporary file is readable only by its owner
  until it is finished. If the file is deleted in the meantime, it is created again with
  its old permissions.
  ([#23](https://github.com/khattori/exyaml/issues/23))
- Time zones and fractional seconds are no longer lost, and text that merely contains
  a date or time is loaded as a string.
  ([#17](https://github.com/khattori/exyaml/issues/17))
- If an element cannot be dumped, `dump_all/2` to an open device no longer leaves the
  `---` of that element in the output, which was loaded as an extra `nil`. The elements
  before it are still written.
  ([#43](https://github.com/khattori/exyaml/issues/43))
- The error for a file that cannot be opened for loading, for example because it does not
  exist, now tells which file it is.
  ([#35](https://github.com/khattori/exyaml/issues/35))
- Loading no longer runs forever if the input ends with a `:` inside an unclosed `{` or
  `[`, such as `"{a:"`. `Exyaml.ParseError` is raised.
- Syntax errors are no longer thrown, so `rescue` handles them. If yamerl reports several
  errors, `Exyaml.ParseError` describes the first one it found.
  ([#38](https://github.com/khattori/exyaml/issues/38))

## 0.3.0 (2026-12-29)

This release fixes many values that did not survive a `dump` followed by a
`load`. The fixes change some of the generated YAML, and files are now read and
written in UTF-8, so please read the next section before upgrading.

### Incompatible changes

- Files given by path are read and written in UTF-8. They were treated as Latin-1
  before. Loading a file that is not valid UTF-8 raises `Exyaml.ParseError`.
  ([#2](https://github.com/khattori/exyaml/issues/2))

  Files that contain characters such as `é` and were written by Exyaml 0.2.1 or
  earlier, or saved in Latin-1 by another program, have to be converted once:

  ```elixir
  latin1 = File.read!("data.yml")
  File.write!("data.yml", :unicode.characters_to_binary(latin1, :latin1))
  ```

  Files that contain only ASCII characters need no conversion. Do not convert a
  file that is already in UTF-8, because that would garble it.

- The output of `dump`, `dump_all`, `dumps` and `dumps_all` changes for the values
  below. Tests that compare the generated YAML may need an update.

  | Value | 0.2.1 | Now |
  |---|---|---|
  | `"true"` | `true` | `'true'` |
  | `"a: b"` | `a: b` | `'a: b'` |
  | `"@a"` | `@a` | `'@a'` |
  | `[:"a: b"]` | `- a: b` | `- 'a: b'` |
  | `%{nil => 1}` | `: 1` | `null: 1` |
  | `%{"a\nb" => 1}` | block starting with `?` | `"a\nb": 1` |
  | `%{[1, 2] => "x"}` | block starting with `?` | `[1, 2]: x` |
  | `"a\r\nb"` | literal block | `"a\r\nb"` |

  The output also changes for some values that Exyaml already loaded back
  correctly:

  - A string that starts with `@` or a backtick, or that contains a byte order
    mark, is quoted. So are strings such as `"%a"`, `"---"` and `"..."` inside
    lists and maps.
  - A string such as `"a\n"` is no longer followed by an extra blank line.
  - A multi-line string whose first non-blank line starts with a tab is
    double-quoted.
  - A key longer than 1024 bytes is written with `? `, as YAML requires.

### Fixed

- Strings that look like another type or like YAML syntax are quoted, so that they
  load back as the same string.
  ([#1](https://github.com/khattori/exyaml/issues/1))
- Multi-line strings keep carriage returns, trailing line breaks and leading
  spaces, and multi-line strings, lists and maps work as map keys.
  ([#7](https://github.com/khattori/exyaml/issues/7))
- Maps with a `nil` key can be loaded back.
  ([#12](https://github.com/khattori/exyaml/issues/12))
- Atoms and `URI` structs are quoted like strings when necessary. They still load
  back as strings. ([#16](https://github.com/khattori/exyaml/issues/16))
- Characters outside Latin-1, such as Japanese, can be written to files, and a byte
  order mark at the start of a file is no longer read as part of the first key or
  value. ([#2](https://github.com/khattori/exyaml/issues/2))
- When dumping to a file fails, an existing file keeps its content and no new file
  is created. The output is written to a temporary file first, so replacing a file
  temporarily needs space for both, and access control lists and extended
  attributes of the old file are lost. There is an exception: if the path is a
  symbolic link, the file has hard links, its owner or permissions cannot be kept,
  or its directory is not writable, the finished output is copied over the file,
  and the old content can be lost if that copy fails, for example because the disk
  is full.
  ([#9](https://github.com/khattori/exyaml/issues/9))
- Files and internal processes are closed when loading or dumping fails.
  ([#19](https://github.com/khattori/exyaml/issues/19))

## 0.2.1 and earlier

See the [commit history](https://github.com/khattori/exyaml/commits/v0.2.1).
