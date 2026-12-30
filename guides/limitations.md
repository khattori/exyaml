# Known limitations

This page lists behavior that may surprise you. Items with a link to an issue are
bugs or gaps in Exyaml that are not fixed in this version.

## Loading

### Aliases of flow collections have the wrong value

If an anchor is on the same line as a collection in flow style, `{...}` or `[...]`, an
alias stands for the first scalar inside the collection, however deeply it is nested,
instead of the collection. An alias of an empty flow collection is also wrong. No error is raised:

```elixir
iex> Exyaml.loads("a: &x {id: 1}\nb: *x")
%{"a" => %{"id" => 1}, "b" => "id"}
```

This comes from yamerl. Use block style, or start a new line after the anchor:

```elixir
iex> Exyaml.loads("a: &x\n  id: 1\nb: *x")
%{"a" => %{"id" => 1}, "b" => %{"id" => 1}}

iex> Exyaml.loads("a: &x\n  {id: 1}\nb: *x")
%{"a" => %{"id" => 1}, "b" => %{"id" => 1}}
```

([#40](https://github.com/khattori/exyaml/issues/40))

### Some text is loaded as the number 0

`-`, `+`, `0x` and `0o` are loaded as 0 when they are a whole value, and so are `0x` and
`0o` with a sign, such as `-0x`. No error is raised. Quote them to get a string:

```elixir
iex> Exyaml.loads("{phone: -, fax: '-'}")
%{"phone" => 0, "fax" => "-"}
```

([#41](https://github.com/khattori/exyaml/issues/41))

### Merge keys are not expanded

`<<` is loaded as an ordinary key:

```elixir
iex> Exyaml.loads("base: &base\n  a: 1\nitem:\n  <<: *base\n  b: 2")
%{"base" => %{"a" => 1}, "item" => %{"<<" => %{"a" => 1}, "b" => 2}}
```

### Some syntax errors are not raised as `ParseError`

- Some invalid escapes in double-quoted text raise `UnicodeConversionError` or
  `ErlangError`. ([#42](https://github.com/khattori/exyaml/issues/42))
- A number or boolean after a `%YAML 1.1` line without a following `---` raises
  `FunctionClauseError`. ([#48](https://github.com/khattori/exyaml/issues/48))
- An alias without an anchor and an unknown directive raise `ArgumentError` if their name
  has characters outside Latin-1, such as `*日本` or `%日本`. So does a block mapping after
  a flow mapping with a key without a value, such as `"{a}\nb: 1"`.
  ([#49](https://github.com/khattori/exyaml/issues/49))

[Files, streams and errors](files-and-errors.md#errors) shows how to handle them.

### Line numbers are wrong after the first document

With multiple documents, the line in `Exyaml.ParseError` is not counted from the start
of the input. ([#11](https://github.com/khattori/exyaml/issues/11))

### Multiple documents are not loaded lazily

`Exyaml.load_all/1` and `Exyaml.loads_all/1` read the whole input before they return.
They do not work for an input that never ends, and need memory for all documents.
([#33](https://github.com/khattori/exyaml/issues/33))

### Devices must be opened with `:utf8`

See [Files, streams and errors](files-and-errors.md#standard-input-and-output-and-other-devices).
([#34](https://github.com/khattori/exyaml/issues/34))

## Dumping

### Sets and keyword lists cannot be loaded again

`MapSet` structs are dumped with the tag `!!set`, and keyword lists that are not empty
with `!!omap`. Exyaml raises `Exyaml.ParseError` for these tags.
([#14](https://github.com/khattori/exyaml/issues/14))

[Data types](data-types.md#from-elixir-to-yaml) shows how to convert them.

### Nested values in keyword lists are broken

If a value in a keyword list is a map, a set, another keyword list, a multi-line string
or a long binary, the output is wrong. Use a map instead of the keyword list.
([#36](https://github.com/khattori/exyaml/issues/36))

### Infinity and NaN become strings

`.inf`, `-.inf` and `.nan` are loaded as `:"+inf"`, `:"-inf"` and `:nan`, but these
atoms are dumped as ordinary strings:

```elixir
iex> ".inf" |> Exyaml.loads() |> Exyaml.dumps()
"+inf\n"
```

([#32](https://github.com/khattori/exyaml/issues/32))

### Some ranges and streams do not raise an error

Ranges and streams are not supported, but not all of them raise an error. Empty ones are
dumped as an empty value, and a stream of two-element tuples is dumped as a map. Convert them with `Enum.to_list/1` first.
([#37](https://github.com/khattori/exyaml/issues/37))

### A file that cannot be opened for dumping raises `MatchError`

If `Exyaml.dump/2` or `Exyaml.dump_all/2` cannot open a path, for example because the
directory does not exist, the error does not contain the path of the file.
([#46](https://github.com/khattori/exyaml/issues/46))

### Dumping to `/dev/stdout` can delete earlier output

If the standard output is redirected to a file, `Exyaml.dump("/dev/stdout", data)`
overwrites what was written before. Use `Exyaml.dump(data)` instead.
([#29](https://github.com/khattori/exyaml/issues/29))

### The output format cannot be configured

There are no options for the indentation, quoting or order of keys. Comments cannot be
written.
