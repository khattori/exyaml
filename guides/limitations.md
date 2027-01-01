# Known limitations

This page lists behavior that may surprise you. Items with a link to an issue are
bugs or gaps in Exyaml that are not fixed in this version.

## Loading

### Merge keys are not expanded

`<<` is loaded as an ordinary key:

```elixir
iex> Exyaml.loads("base: &base\n  a: 1\nitem:\n  <<: *base\n  b: 2")
%{"base" => %{"a" => 1}, "item" => %{"<<" => %{"a" => 1}, "b" => 2}}
```

### Aliases can copy a limited number of values

Each alias copies the value of its anchor, including everything inside it. For the whole
input, aliases can copy 1,000,000 values plus one for each byte read so far, up to the end
of the line with the alias. Beyond that, `Exyaml.ParseError` is raised with the message
`Too many values copied by aliases`.

Each collection, key and scalar is a value. Every 64 characters of a string, and every 64
bytes of a binary or an integer, count as another value. The limit cannot be changed.

### Some keys that start with `? ` cannot be loaded

Exyaml does not write these forms, except that version 0.4.0 or earlier wrote a set inside
a set like in the last item, and version 0.2.1 or earlier wrote `? : 1`.

- If a key that starts with `? ` is itself a block mapping whose first key starts with
  `? `, such as `"? ? a\n  : 1"`, `Exyaml.ParseError` is raised. Write the inner mapping in
  flow style:

  ```elixir
  iex> Exyaml.loads("? {a: 1}\n")
  %{%{"a" => 1} => nil}
  ```

- If the inner block mapping starts with an empty key, such as `"? : 1"` or `"?\n  : 1"`,
  `Exyaml.ParseError` is raised, too. Write the inner mapping in flow style, such as
  `? {: 1}`, or write the key as `null`, such as `? null: 1`.
- A block style `!!set` directly after `? `, such as `"? !!set\n  ? a"`, raises
  `Exyaml.ParseError`, and so does a `!!map` whose first key starts with `? `. Write them in
  flow style, such as `? !!set {a}`.

### Some block mappings cannot start with an empty key

A block mapping whose first key is empty raises `Exyaml.ParseError`, although it is valid YAML,
if it is the whole document, such as `": a"`, or an item of a list, such as `"- : a"`. Write the
key as `null`:

```elixir
iex> Exyaml.loads("null: a\nb: 1\n")
%{nil => "a", "b" => 1}
```

Later keys can be empty, as in `"b: 1\n: a"`, and so can the first key of a mapping that is the
value of another key, as in `"k:\n  : a"`.

### Some flow collections with empty values or tags cannot be loaded

These forms raise `Exyaml.ParseError`, although they are valid YAML:

- A pair without braces after an empty item that has an anchor or a tag, in a list that does not
  start its line, such as `k: [&x , a: 1]`. Write the empty item explicitly, such as
  `k: [&x null, a: 1]`. The same applies after a flow collection with an empty value inside,
  such as `k: [{a}, b: 1]`. Write `k: [{a: null}, b: 1]`.
- A key without a value after `? ` in a list, such as `[? a]`. Write `[a: ]` instead.
- Many flow collections on the line after their tag, if there is another tag inside, such as
  `"k: !!map\n  {a: !!str b}"`. Write both on the same line, such as `k: !!map {a: !!str b}`.
- A flow collection as a key, if there is a tag inside, after an empty value with a tag, such as
  `k: {a: !!str , [!!str b]: 1}`. Write the empty value explicitly, such as
  `k: {a: !!str "", [!!str b]: 1}`.

### Some text that needs quotes is loaded without them

In YAML, text that starts with `%`, `@` or `` ` `` needs quotes. Exyaml also loads it without
quotes:

```elixir
iex> Exyaml.loads("format: %d items\nuser: @me")
%{"format" => "%d items", "user" => "@me"}
```

Version 0.2.1 or earlier wrote such text without quotes. Other YAML tools may reject it, so add
quotes, or load the file and dump it again.

There are two exceptions for lines that start with `%`:

- Before the first content of the input, or before the first content after `...`, such a line is
  always a directive, even after comments and blank lines. If nothing else follows, there is no
  error, and the line is lost: `Exyaml.loads("%d: 1")` returns `nil`.
- After `---` or the content of a document, a line that starts with `%TAG ` or `%YAML ` is likely
  a directive that needs a `...` line before it, and raises `Exyaml.ParseError`. It is still
  loaded as text if it continues text from the line before, or inside `[...]` or `{...}`.

### Large flow collections are slow to load

If the whole input is a flow collection, such as a large JSON document, the time to load it
grows with about the square of its size, even if it has line breaks: 50 KB can take more than
a second, and 100 KB about four times as long. A flow collection at the start of a line can
turn out to be a key, and until that is known, the parser goes through everything it has read
again and again. ([#96](https://github.com/khattori/exyaml/issues/96))

A flow collection after `- ` or `? `, or on the line after `key:` or `---`, is slow for the
same reason. One on the same line as its key, such as `key: [1, 2]`, is not.

If the input is JSON, remove the whitespace at its start, and write `--- ` before it, so that
the first `[` or `{` is on the same line as `---`. Valid JSON is loaded correctly, and much
faster:

```elixir
iex> json = ~s([{"id": 1, "tags": ["a", "b"]}])
iex> Exyaml.loads("--- " <> String.trim_leading(json))
[%{"id" => 1, "tags" => ["a", "b"]}]
```

For a file, use `Exyaml.loads("--- " <> String.trim_leading(File.read!(path)))` instead of
`Exyaml.load(path)`. Some errors are different, though: a file that is not in UTF-8 raises
`IO.StreamError` instead of `Exyaml.ParseError`. If the JSON is not valid, the message and
position can change, and line numbers do not count the lines removed from the start.

Deeply nested collections are slow even with `--- `, and so are some other inputs with many
brackets, aliases or tags on one line. Limit the size of input that you do not trust before
you load it.

### Multiple documents are not loaded lazily

All functions that load read the whole input before they return, so they do not work for an
input that never ends. `Exyaml.load_all/1` and `Exyaml.loads_all/1` return a list, and need
memory for all documents.

`Exyaml.load/1` and `Exyaml.loads/1` raise `Exyaml.DocumentError` for more than one document
only after they have read the whole input. If there is an error in a later document, they raise
that error instead.

### Devices must be opened with `:utf8`

See [Files, streams and errors](files-and-errors.md#standard-input-and-output-and-other-devices).

## Dumping

### Dumping to `/dev/fd/3` can delete earlier output

If a file descriptor other than the standard output and the standard error is redirected to
a file, dumping to its path, such as `/dev/fd/3`, overwrites what was written before.
`/dev/stdout`, `/dev/stderr`, `/dev/fd/1` and `/dev/fd/2` do not have this limitation, but
unusual paths for them, such as `/proc/1234/fd/1` or `/dev/fd/../fd/1`, do.

### The output format cannot be configured

There are no options for the indentation, quoting or order of keys. Comments cannot be
written.
