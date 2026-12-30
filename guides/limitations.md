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

### Some keys that start with `? ` are not read correctly

Exyaml does not write these forms, except that version 0.4.0 or earlier wrote a set inside
a set like in the last item.

- If a key that starts with `? ` is itself a block mapping whose first key starts with
  `? `, the key and the value are mixed up. No error is raised:

  ```elixir
  iex> Exyaml.loads("? ? a\n  : 1\n")
  %{nil => %{"a" => 1}}
  ```

  Write the inner mapping in flow style:

  ```elixir
  iex> Exyaml.loads("? {a: 1}\n")
  %{%{"a" => 1} => nil}
  ```

  ([#58](https://github.com/khattori/exyaml/issues/58))

- If a key that starts with `? ` has no value and is followed by an ordinary key of the same
  mapping, such as `"? a\nb: 1"`, `Exyaml.ParseError` is raised. Add a line with `:` after
  the first key. ([#57](https://github.com/khattori/exyaml/issues/57))
- A block style `!!set` directly after `? `, such as `"? !!set\n  ? a"`, raises
  `Exyaml.ParseError`. Write it in flow style, such as `? !!set {a}`.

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

### Dumping to `/dev/stdout` can delete earlier output

If the standard output is redirected to a file, `Exyaml.dump("/dev/stdout", data)`
overwrites what was written before. Use `Exyaml.dump(data)` instead.
([#29](https://github.com/khattori/exyaml/issues/29))

### The output format cannot be configured

There are no options for the indentation, quoting or order of keys. Comments cannot be
written.
