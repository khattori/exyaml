# Exyaml

Exyaml is a YAML parser and emitter for Elixir. It loads YAML into plain Elixir data,
such as maps, lists, strings and dates, and dumps Elixir data as YAML. It is built on
top of [yamerl](https://hex.pm/packages/yamerl), a YAML parser written in Erlang.

## Installation

Add `exyaml` to the dependencies in `mix.exs`, and run `mix deps.get`. Exyaml requires
Elixir 1.18 or later.

```elixir
def deps do
  [
    {:exyaml, "~> 0.10.0"}
  ]
end
```

## Usage

Load and dump strings with `loads` and `dumps`:

```elixir
iex> Exyaml.loads("name: Alice\nlanguages: [Elixir, Erlang]\n")
%{"name" => "Alice", "languages" => ["Elixir", "Erlang"]}

iex> Exyaml.dumps(%{"name" => "Alice", "since" => ~D[2020-07-24]})
"name: Alice\nsince: 2020-07-24\n"
```

Load and dump files with `load` and `dump`:

```elixir
config = Exyaml.load("config.yml") || %{}
Exyaml.dump("config.yml", Map.put(config, "debug", true))
```

Map keys are loaded as strings, not as atoms, unless you use the option `:keys`. Comments
and formatting are not kept when a file is loaded and dumped again.

## Documentation

- [Getting started](guides/getting-started.md)
- [Data types](guides/data-types.md): how YAML and Elixir values correspond
- [Files, streams and errors](guides/files-and-errors.md)
- [Known limitations](guides/limitations.md): read this before you rely on Exyaml for
  data that you do not control
- [API reference](https://hexdocs.pm/exyaml/Exyaml.html)
- [Changelog](CHANGELOG.md)

The guides in the repository describe the `main` branch. For a released version, see
[HexDocs](https://hexdocs.pm/exyaml).

## License

Exyaml is released under the
[MIT License](https://github.com/khattori/exyaml/blob/main/LICENSE).
