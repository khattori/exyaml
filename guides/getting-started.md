# Getting started

This guide shows how to load and dump YAML. To install Exyaml, see the
[README](../README.md).

## Choose a function

| | One document | Multiple documents |
|---|---|---|
| Load from a string | `Exyaml.loads/1` | `Exyaml.loads_all/1` |
| Load from a file or device | `Exyaml.load/1` | `Exyaml.load_all/1` |
| Dump to a string | `Exyaml.dumps/1` | `Exyaml.dumps_all/1` |
| Dump to a file or device | `Exyaml.dump/2` | `Exyaml.dump_all/2` |

An `s` at the end of the verb stands for "string". The functions without it take the path
of a file or a device as the first argument. If you leave it out, they use the standard
input or output, so `Exyaml.dump("config.yml")` prints the text `config.yml`.

## Load YAML

A mapping becomes a map, and a sequence becomes a list:

```elixir
iex> Exyaml.loads("""
...> server:
...>   host: example.com
...>   port: 8080
...>   tags:
...>     - web
...>     - public
...> """)
%{"server" => %{"host" => "example.com", "port" => 8080, "tags" => ["web", "public"]}}
```

Keys are strings by default, so read the values with `config["server"]["port"]`, not with
`config.server.port`. Exyaml does not create atoms from the names in the input. To use
atoms that already exist as keys, see the option `:keys` of `Exyaml.load/2`.

An empty document is loaded as `nil`:

```elixir
iex> Exyaml.loads("")
nil
```

JSON can be loaded too, as almost all JSON is also YAML. A large JSON document is slow to load,
so see [how to load it faster](limitations.md#large-flow-collections-are-slow-to-load).

## Dump data

```elixir
iex> Exyaml.dumps(%{"host" => "example.com", "tags" => ["web", "public"]})
"host: example.com\ntags:\n  - web\n  - public\n"
```

Strings that would be read as another type are quoted, so they stay strings:

```elixir
iex> Exyaml.dumps(["8080", "true", "2020-07-24", "plain text"])
"- '8080'\n- 'true'\n- '2020-07-24'\n- plain text\n"
```

Atoms are dumped as strings, so atom keys come back as string keys by default:

```elixir
iex> %{port: 8080} |> Exyaml.dumps() |> Exyaml.loads()
%{"port" => 8080}
```

## Edit a file

```elixir
config = Exyaml.load("config.yml") || %{}
Exyaml.dump("config.yml", Map.put(config, "debug", true))
```

`|| %{}` is for a file that is empty or has only comments, which is loaded as `nil`.

Only the data is kept. Comments, the order of the keys, anchors and the style of the
original file are lost.

## Next steps

- [Data types](data-types.md) lists how values are converted.
- [Files, streams and errors](files-and-errors.md) covers encodings, multiple documents
  and error handling.
- [Known limitations](limitations.md) lists what does not work yet.
