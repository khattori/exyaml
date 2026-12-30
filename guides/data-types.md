# Data types

## From YAML to Elixir

| YAML | Elixir |
|---|---|
| `null`, `~` or no value | `nil` |
| `true`, `false` | `true`, `false` |
| `123`, `0x1F`, `0o17` | integer |
| `1.5`, `.5`, `1e3` | float |
| `.inf`, `-.inf`, `.nan` | `:"+inf"`, `:"-inf"`, `:nan` |
| `2020-07-24` | `Date` |
| `12:34:56` | `Time` |
| `2020-07-24 12:34:56` | `NaiveDateTime` |
| `2020-07-24T12:34:56Z` | `DateTime` in UTC |
| `!!binary AQI=` | binary |
| other text, and any quoted text | string |
| sequence | list |
| mapping | map |

The type `t:Exyaml.value/0` describes all values that can be loaded.

### Text that stays a string

`yes`, `no`, `on` and `off` are strings, not booleans:

```elixir
iex> Exyaml.loads("[yes, no, on, off]")
["yes", "no", "on", "off"]
```

Quote text in YAML to keep it a string:

```elixir
iex> Exyaml.loads("[1.10, '1.10']")
[1.1, "1.10"]
```

A number with a leading zero is a decimal number, so quote values such as postal codes:

```elixir
iex> Exyaml.loads("[0123, '0123']")
[123, "0123"]
```

### Dates and times

A date with a time zone is converted to UTC, and the original offset is not kept:

```elixir
iex> Exyaml.loads("2020-07-24T09:00:00+09:00")
~U[2020-07-24 00:00:00Z]
```

Text is loaded as a date or time only if it is one as a whole and exists in the
calendar:

```elixir
iex> Exyaml.loads("[due 2020-07-24, 2020-02-30]")
["due 2020-07-24", "2020-02-30"]
```

See `Exyaml.load/1` for the details.

### Maps

Keys can have any type, not only strings:

```elixir
iex> Exyaml.loads("1: one\ntrue: yes")
%{1 => "one", true => "yes"}
```

If a key occurs more than once, the last value is used, and no error is raised:

```elixir
iex> Exyaml.loads("a: 1\na: 2")
%{"a" => 2}
```

### Tags

The tags `!!str`, `!!int`, `!!float`, `!!bool`, `!!null`, `!!binary`, `!!seq`, `!!map`,
`!!set` and `!!omap` are supported:

```elixir
iex> Exyaml.loads("!!str 123")
"123"
```

`!!set` is loaded as a `MapSet`, and the ordered map `!!omap` as a list of tuples:

```elixir
iex> Exyaml.loads("!!set\n? 1\n? 2")
MapSet.new([1, 2])

iex> Exyaml.loads("!!omap\n- b: 1\n- a: 2")
[{"b", 1}, {"a", 2}]
```

A set whose keys have values, and an ordered map with an entry that is not a mapping with
one key, raise `Exyaml.ParseError`.

Other tags, such as `!!timestamp` and custom tags, raise `Exyaml.ParseError`, too.

## From Elixir to YAML

The last column shows what you get when you load the output again without options. The
option `keys: :existing_atoms`, which is described below, can restore atom keys.

| Elixir | Output | Loaded again |
|---|---|---|
| `nil` | no value | `nil` |
| `true`, `false` | `true`, `false` | same |
| `123`, `1.5` | `123`, `1.5` | same |
| `:"+inf"`, `:"-inf"`, `:nan` | `.inf`, `-.inf`, `.nan` | same |
| `"text"` | `text` | same |
| `"123"` | `'123'` | same |
| `"a\nb"` | literal block | same |
| `<<255, 0>>` | `!!binary /wA=` | same |
| other atoms, such as `:name` | `name` | `"name"` |
| `Date`, `Time`, `NaiveDateTime` | `2020-07-24` and so on | same |
| `DateTime` | `2020-07-24 12:34:56Z` | `DateTime` in UTC |
| `URI` | `https://example.com` | string |
| list | sequence | same |
| map | mapping | map, with atom keys as strings |
| `MapSet` | `!!set` | `MapSet`, with atoms as strings |
| keyword list | `!!omap` | list of tuples, with atom keys as strings |
| other list of two-element tuples | `!!omap` | same, with atom keys as strings |

The atoms `:"+inf"`, `:"-inf"` and `:nan` stand for numbers, also as keys and in sets. To
write the text `nan`, use the string `"nan"`:

```elixir
iex> Exyaml.dumps([:nan, "nan"])
"- .nan\n- nan\n"
```

Dates with a year outside 0 to 9999 are loaded as strings.

Keys such as `:a` and `"a"` are different in Elixir, but the same in YAML. If a map has
both, only one of the values is left after loading. In a set, they become one element:

```elixir
iex> %{:a => 1, "a" => 2} |> Exyaml.dumps() |> Exyaml.loads() |> map_size()
1

iex> MapSet.new([:a, "a"]) |> Exyaml.dumps() |> Exyaml.loads()
MapSet.new(["a"])
```

By default, the keys of a keyword list become strings, like the atom keys of a map. The order and
duplicate keys are kept:

```elixir
iex> [timeout: 5000, retry: 3] |> Exyaml.dumps() |> Exyaml.loads()
[{"timeout", 5000}, {"retry", 3}]
```

Use the option `keys: :existing_atoms` to get atoms as keys of maps and keyword lists:

```elixir
iex> yaml = Exyaml.dumps(timeout: 5000, retry: %{count: 3})
iex> Exyaml.loads(yaml, keys: :existing_atoms)
[timeout: 5000, retry: %{count: 3}]
```

If one of the keys is not the name of an existing atom, all string keys of that map stay
strings, so the result can depend on the code that has been loaded. The same applies if
one of the keys is a name with a special meaning, such as `"true"`. See `Exyaml.load/2`
for the details. Do not turn keys from untrusted YAML into atoms with `String.to_atom/1`,
because atoms are never removed from memory.

An empty keyword list is the same as an empty list.

### Values that are not supported

Ranges, functions and most structs are not supported. Neither are tuples, except in lists
that contain only two-element tuples. Most of these values raise an error, but
[some ranges and streams](limitations.md#some-ranges-and-streams-do-not-raise-an-error)
are dumped as something else. Convert them to a supported value first, for example a
tuple with `Tuple.to_list/1` and your own struct with `Map.from_struct/1`:

```elixir
iex> Exyaml.dumps(Tuple.to_list({1, 2}))
"- 1\n- 2\n"

iex> Exyaml.dumps(Enum.to_list(1..3))
"- 1\n- 2\n- 3\n"
```

There is no protocol to add support for your own structs.
