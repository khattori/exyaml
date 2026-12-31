# Files, streams and errors

## Files

`Exyaml.load/1` and `Exyaml.dump/2` take the path of a file:

```elixir
data = Exyaml.load("data.yml")
Exyaml.dump("data.yml", data)
```

Files are read and written in UTF-8. If dumping fails, an existing file normally keeps
its content. `Exyaml.dump/2` describes the exceptions, and how symbolic links and
permissions are handled.

Files written by Exyaml 0.2.1 or earlier may have to be converted once. See
`Exyaml.load/1`.

## Standard input and output, and other devices

Without a path, Exyaml uses the standard input and output:

```elixir
Exyaml.load() |> Exyaml.dump()
```

The locale must use UTF-8, for example `LANG=C.UTF-8`. With another locale, such as
`LC_ALL=C`, characters outside ASCII are garbled without an error. The input must be in
UTF-8 too: unlike in a file, invalid bytes in the standard input are not reported, but
garbled.

You can also pass an open device. Open files with `:utf8`:

```elixir
File.open!("log.yml", [:append, :utf8], fn device ->
  Exyaml.dump_all(device, [%{"event" => "started"}])
end)
```

Without `:utf8`, characters outside ASCII are garbled when loading, without an error.
When dumping, they are garbled or raise an error.

## Multiple documents

`Exyaml.dumps_all/1` and `Exyaml.dump_all/2` write each element as a document of its
own, and `Exyaml.loads_all/1` and `Exyaml.load_all/1` read them back:

```elixir
iex> Exyaml.dumps_all([%{"id" => 1}, %{"id" => 2}])
"---\nid: 1\n---\nid: 2\n"

iex> Exyaml.loads_all("---\nid: 1\n---\nid: 2\n") |> Enum.to_list()
[%{"id" => 1}, %{"id" => 2}]
```

`Exyaml.dump_all/2` takes any enumerable, so a stream is written one element at a time.
Loading, however, reads the whole input before the first document is returned.

`Exyaml.load/1` and `Exyaml.loads/1` accept only one document:

```elixir
iex> Exyaml.loads("---\nid: 1\n---\nid: 2\n")
** (Exyaml.DocumentError) found multiple document
```

## Errors

There are no functions that return `{:ok, value}` or `{:error, reason}`. Errors are
raised:

| Situation | Raised |
|---|---|
| Invalid YAML, an unsupported tag, [too many values copied by aliases](limitations.md#aliases-can-copy-a-limited-number-of-values), or a file that is not in UTF-8 | `Exyaml.ParseError` |
| A string that is not in UTF-8 | `IO.StreamError` |
| Some invalid escapes in double-quoted text, such as `"\x0x"` | `UnicodeConversionError` or `ErlangError` |
| A number or boolean after a `%YAML 1.1` line without a following `---`, as described in the [known limitations](limitations.md#some-syntax-errors-are-not-raised-as-parseerror) | `FunctionClauseError` |
| Valid YAML with [some flow collections that cannot be loaded](limitations.md#some-flow-collections-with-an-empty-value-cannot-be-loaded) | `Exyaml.ParseError` |
| More than one document in `load` or `loads` | `Exyaml.DocumentError` |
| The file cannot be opened, or a temporary file for the output cannot be created | `File.Error` |
| The value cannot be dumped | `ArgumentError` for structs, usually `FunctionClauseError` for other values, including streams that are functions |
| The value for `dump_all` or `dumps_all` is not enumerable | `Protocol.UndefinedError` |
| The output cannot be written, for example because the disk is full | usually `ArgumentError`, or `File.Error` if the finished output cannot replace the old file |
| The output was only partly copied over the old file | `File.CopyError` |

`Exyaml.ParseError` has the fields `line` and `col`, which can be `nil`. Use
`Exception.message/1` to get the text of the error, because the field `message` is not
always a string. The text includes the position:

```elixir
iex> Exyaml.loads("- 1\nfoo: bar")
** (Exyaml.ParseError) Invalid sequence: line 2, col 1
```

To handle errors as values, wrap the call:

```elixir
def parse(text) when is_binary(text) do
  {:ok, Exyaml.loads(text)}
rescue
  error in [
    Exyaml.ParseError,
    Exyaml.DocumentError,
    IO.StreamError,
    UnicodeConversionError,
    ErlangError,
    FunctionClauseError
  ] ->
    {:error, Exception.message(error)}
end
```

The last three exceptions are needed because of a
[known limitation](limitations.md#some-syntax-errors-are-not-raised-as-parseerror).
