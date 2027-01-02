defmodule Exyaml do
  @moduledoc """
  Exyaml is YAML dumper/loader for Elixir.
  """

  alias Exyaml.Dumper
  alias Exyaml.FileWriter
  alias Exyaml.Loader

  @version Mix.Project.config()[:version]

  @typedoc """
  A value loaded from YAML.

  `:"+inf"`, `:"-inf"` and `:nan` stand for the YAML values `.inf`, `-.inf` and `.nan`.
  """
  @type value ::
          nil
          | boolean()
          | number()
          | :"+inf"
          | :"-inf"
          | :nan
          | binary()
          | Date.t()
          | Time.t()
          | NaiveDateTime.t()
          | DateTime.t()
          | [value()]
          | [{value() | atom(), value()}]
          | MapSet.t(value())
          | %{optional(value() | atom()) => value()}

  @typedoc """
  An option for loading. See `load/2`.
  """
  @type load_option :: {:keys, :strings | :existing_atoms}

  @doc """
  Get version.

  ## Examples

      iex> Exyaml.version()
      "#{@version}"

  """
  @spec version() :: String.t()
  def version(), do: @version

  @doc ~S"""
  Load YAML data from device or file.

  When a path is given, the file must be encoded in UTF-8. A byte order mark is
  skipped. `Exyaml.ParseError` is raised if the file is not valid UTF-8, and
  `File.Error` if it cannot be opened.

  When a device is given, a file must have been opened with `:utf8`, for example with
  `File.open(path, [:read, :utf8])`. Otherwise, characters outside ASCII are garbled,
  usually without an error, and a byte order mark is not skipped. The standard input
  needs a UTF-8 locale, as described in
  [Files, streams and errors](guides/files-and-errors.md#standard-input-and-output-and-other-devices).

  A large JSON document is slow to load, and so is any large `[...]` or `{...}` in a place
  where it can be a key, such as at the start of a line, after `- ` or in a list. See
  [how to avoid this](guides/limitations.md#large-flow-collections-are-slow-to-load).

  ## Options

  - `:keys` - how to load the keys of maps and ordered maps (`!!omap`) that are strings:
    - `:strings` (default) - as strings
    - `:existing_atoms` - as atoms, if all keys of the same map that are strings are
      names of atoms that already exist, and otherwise as strings. No new atoms are
      created, so this is safe for untrusted input

  With `:existing_atoms`, the result depends on the code that has been loaded, because an
  atom exists only after a module that contains it has been loaded. The keys also stay
  strings if one of them is `"true"`, `"false"`, `"nil"`, `"nan"`, `"+inf"`, `"-inf"` or
  `"__struct__"`, because these atoms have a special meaning. Values and the elements of
  lists and sets are never turned into atoms.

  ## Files written by Exyaml 0.2.1 or earlier

  `dump/2` and `dump_all/2` used to write files in Latin-1, so a file that
  contains characters such as `é` has to be converted once:

      latin1 = File.read!("data.yml")
      File.write!("data.yml", :unicode.characters_to_binary(latin1, :latin1))

  Files that contain only ASCII characters need no conversion. Do not convert a
  file that is already in UTF-8, because that would garble it.

  ## Dates and times

  Unquoted text that is a date or time as a whole is loaded as follows.

  | YAML | Result |
  |---|---|
  | `2020-07-24` | `Date` |
  | `12:34:56`, `12:34:56.5` | `Time` |
  | `2020-07-24 12:34:56` | `NaiveDateTime` |
  | `2020-07-24T12:34:56Z`, `2020-07-24T12:34:56+09:00` | `DateTime` in UTC |

  The original offset is not kept, so map keys that stand for the same time in
  different time zones become one key. Digits after microseconds are dropped. A date
  or time that does not exist, such as `2020-02-30`, or whose year in UTC does not
  have four digits is loaded as a string.
  """
  @spec load() :: value()
  @spec load(IO.device() | String.t()) :: value()
  @spec load(IO.device() | String.t(), [load_option()]) :: value()
  def load(device_or_path \\ :stdio, opts \\ []), do: in_wrap(device_or_path, :load, opts)

  @doc ~S"""
  Load multiple YAML documents from device or file and return them as a list.

  The whole input is read before the list is returned, also if only the first documents are
  needed. An empty input returns an empty list. Large JSON documents, and some other large
  `[...]` or `{...}`, are slow to load, as described in `load/2`.

  Files must be encoded in UTF-8, files that are given as a device must have been opened
  with `:utf8`, and the standard input needs a UTF-8 locale, as described in `load/2`.
  `File.Error` is raised if a file cannot be opened. The options are the same as for
  `load/2`.
  """
  @spec load_all() :: [value()]
  @spec load_all(IO.device() | String.t()) :: [value()]
  @spec load_all(IO.device() | String.t(), [load_option()]) :: [value()]
  def load_all(device_or_path \\ :stdio, opts \\ []),
    do: in_wrap(device_or_path, :load_all, opts)

  @doc ~S"""
  Load YAML data from string.

  The options are the same as for `load/2`. Large JSON documents, and some other large
  `[...]` or `{...}`, are slow to load, as described there.

  ## Examples

      iex> Exyaml.loads("")
      nil

      iex> Exyaml.loads("null")
      nil

      iex> Exyaml.loads("true")
      true

      iex> Exyaml.loads("hello")
      "hello"

      iex> Exyaml.loads("-123")
      -123

      iex> Exyaml.loads("3.1415926")
      3.1415926

      iex> Exyaml.loads("12:34:56")
      ~T[12:34:56]

      iex> Exyaml.loads("2020-07-24")
      ~D[2020-07-24]

      iex> Exyaml.loads("2000-01-01 00:00:00")
      ~N[2000-01-01 00:00:00]

      iex> Exyaml.loads("2000-01-01T09:00:00+09:00")
      ~U[2000-01-01 00:00:00Z]

      iex> Exyaml.loads("due 2020-07-24")
      "due 2020-07-24"

      iex> Exyaml.loads("!!binary AQIDBAU=")
      <<1, 2, 3, 4, 5>>

      iex> Exyaml.loads("foo: bar")
      %{"foo" => "bar"}

      iex> Exyaml.loads("foo: bar", keys: :existing_atoms)
      %{foo: "bar"}

      iex> Exyaml.loads("- 1")
      [1]

      iex> Exyaml.loads("- 1\nfoo: bar")
      ** (Exyaml.ParseError) Invalid sequence: line 2, col 1

      iex> Exyaml.loads("foo: bar\n-")
      ** (Exyaml.ParseError) Unexpected value after another value: line 2, col 1

      iex> Exyaml.loads("---\n---\n")
      ** (Exyaml.DocumentError) found multiple document

      iex> Exyaml.loads("invalid \f")
      ** (Exyaml.ParseError) Invalid character found: line 1, col 9

  """
  @spec loads(String.t()) :: value()
  @spec loads(String.t(), [load_option()]) :: value()
  def loads(text, opts \\ []) when is_binary(text), do: string_in_wrap(:load, text, opts)

  @doc ~S"""
  Load multiple YAML documents from string and return them as a list.

  All documents are loaded before the list is returned. An empty string returns an empty
  list. The options are the same as for `load/2`. Large JSON documents, and some other large
  `[...]` or `{...}`, are slow to load, as described there.

  ## Examples

      iex> Exyaml.loads_all("---\n---\n")
      [nil, nil]

      iex> Exyaml.loads_all("---\ntest\n...\n")
      ["test"]

  """
  @spec loads_all(String.t()) :: [value()]
  @spec loads_all(String.t(), [load_option()]) :: [value()]
  def loads_all(text, opts \\ []) when is_binary(text),
    do: string_in_wrap(:load_all, text, opts)

  @doc ~S"""
  Dump data into device or file.

  ## Supported values

  The following values can be dumped, also inside lists, sets and maps:

  - `nil`, booleans and other atoms
  - integers and floats
  - strings and other binaries
  - `Date`, `Time`, `NaiveDateTime`, `DateTime` and `URI` structs
  - lists, including keyword lists
  - `MapSet` structs and maps

  The atoms `:"+inf"`, `:"-inf"` and `:nan` are dumped as the numbers `.inf`, `-.inf` and
  `.nan`, also as keys. Other atoms, except `nil` and booleans, are dumped as strings.

  Keyword lists are dumped as an ordered map (`!!omap`), and so are other lists that
  contain only two-element tuples, such as `[{"a", 1}]`. When an ordered map is loaded,
  atoms used as keys become strings, as in maps, except `:"+inf"`, `:"-inf"` and `:nan`.

  Other values, such as tuples, ranges, functions and other structs, are not
  supported and raise an error. For structs, such as ranges, this is an `ArgumentError`.

  ## Files

  When a path is given, the file is written in UTF-8. If dumping fails, an
  existing file keeps its content. `File.Error` is raised if the file cannot be
  opened, if a temporary file for the output cannot be created, or if the finished
  output cannot replace the file.

  Attributes of an existing file other than its owner and permissions, such as access
  control lists, may not be kept.

  If the path is a symbolic link, the file has hard links, its owner or permissions
  cannot be kept, or its directory is not writable, the finished output is copied
  over the file. The space for it is reserved first, so the file normally keeps its
  content when the disk is full. If the copy still fails after the old content has
  been changed, `File.CopyError` is raised, and the finished output is left in the
  temporary file that the message names. While the output is being copied, other
  processes can see a mix of the old and the new content.

  If the path is `/dev/stdout` or `/dev/stderr` and it is redirected to a file, the
  finished output is added after the earlier output instead, without reserving the space.

  When a device is given, a file must have been opened with `:utf8`, for example with
  `File.open(path, [:write, :utf8])`. Otherwise, characters outside ASCII are garbled
  without an error or raise an `ErlangError`. The standard output needs a UTF-8 locale,
  as described in
  [Files, streams and errors](guides/files-and-errors.md#standard-input-and-output-and-other-devices).

  The output is written directly to a device, so if dumping fails, it can be empty or
  incomplete.
  """
  @spec dump(term()) :: :ok
  @spec dump(IO.device() | String.t(), term()) :: :ok
  def dump(device_or_path \\ :stdio, data)
  def dump(path, data) when is_binary(path), do: file_out_wrap(path, :dump, data)
  def dump(device, data), do: Dumper.dump(device, data)

  @doc ~S"""
  Dump enumerable data into device or file as multiple documents.

  Each element can be any value that `dump/2` supports.

  When a path is given, the file is written in UTF-8. If dumping fails, an
  existing file keeps its content. `File.Error` is raised if the file cannot be
  opened, if a temporary file for the output cannot be created, or if the finished
  output cannot replace the file.

  Attributes of an existing file other than its owner and permissions, such as access
  control lists, may not be kept.

  If the path is a symbolic link, the file has hard links, its owner or permissions
  cannot be kept, or its directory is not writable, the finished output is copied
  over the file. The space for it is reserved first, so the file normally keeps its
  content when the disk is full. If the copy still fails after the old content has
  been changed, `File.CopyError` is raised, and the finished output is left in the
  temporary file that the message names. While the output is being copied, other
  processes can see a mix of the old and the new content.

  If the path is `/dev/stdout` or `/dev/stderr` and it is redirected to a file, the
  finished output is added after the earlier output instead, without reserving the space.

  When a device is given, a file must have been opened with `:utf8`, for example with
  `File.open(path, [:write, :utf8])`. Otherwise, characters outside ASCII are garbled
  without an error or raise an `ErlangError`. The standard output needs a UTF-8 locale,
  as described in
  [Files, streams and errors](guides/files-and-errors.md#standard-input-and-output-and-other-devices).

  The output is written directly to a device, so if dumping fails, it can be empty or
  incomplete.
  """
  @spec dump_all(Enumerable.t()) :: :ok
  @spec dump_all(IO.device() | String.t(), Enumerable.t()) :: :ok
  def dump_all(device_or_path \\ :stdio, data)

  def dump_all(path, enumerable) when is_binary(path),
    do: file_out_wrap(path, :dump_all, enumerable)

  def dump_all(device, enumerable), do: Dumper.dump_all(device, enumerable)

  @doc ~S"""
  Dump data into YAML formatted string.

  See `dump/2` for the supported values.

  ## Examples

      iex> Exyaml.dumps(nil)
      "\n"

      iex> Exyaml.dumps("")
      "''\n"

      iex> Exyaml.dumps(1.23)
      "1.23\n"

      iex> Exyaml.dumps(0)
      "0\n"

      iex> Exyaml.dumps(:this_is_atom)
      "this_is_atom\n"

      iex> Exyaml.dumps("foo\nbar")
      "|-\n  foo\n  bar\n"

      iex> Exyaml.dumps(~D[2020-07-06])
      "2020-07-06\n"

      iex> Exyaml.dumps(~U[2020-12-31 23:59:59Z])
      "2020-12-31 23:59:59Z\n"

      iex> Exyaml.dumps(~N[2021-01-01 00:00:00])
      "2021-01-01 00:00:00\n"

      iex> Exyaml.dumps(~T[12:34:56])
      "12:34:56\n"

      iex> Exyaml.dumps("foo\nbar\nbaz\n")
      "|\n  foo\n  bar\n  baz\n"

      iex> Exyaml.dumps(<<1, 2, 3, 4>>)
      "!!binary AQIDBA==\n"

      iex> Exyaml.dumps(%{"foo" => "bar"})
      "foo: bar\n"

      iex> Exyaml.dumps([1, 2, "foo", true])
      "- 1\n- 2\n- foo\n- true\n"

      iex> Exyaml.dumps(MapSet.new([1, 2, 3]))
      "!!set\n? 1\n? 2\n? 3\n"

      iex> Exyaml.dumps([foo: 123, bar: "hoge"])
      "!!omap\n- foo: 123\n- bar: hoge\n"

      iex> Exyaml.dumps([{"foo", 123}, {"bar", "hoge"}])
      "!!omap\n- foo: 123\n- bar: hoge\n"

      iex> Stream.cycle(["test message" <> <<1,2,3,4,5>>]) |> Enum.take(10) |> Enum.join |> Exyaml.dumps
      "!!binary |\n  dGVzdCBtZXNzYWdlAQIDBAV0ZXN0IG1lc3NhZ2UBAgMEBXRlc3QgbWVzc2FnZQECAwQFdGVzdCBt\n  ZXNzYWdlAQIDBAV0ZXN0IG1lc3NhZ2UBAgMEBXRlc3QgbWVzc2FnZQECAwQFdGVzdCBtZXNzYWdl\n  AQIDBAV0ZXN0IG1lc3NhZ2UBAgMEBXRlc3QgbWVzc2FnZQECAwQFdGVzdCBtZXNzYWdlAQIDBAU=\n"

  """
  @spec dumps(term()) :: String.t()
  def dumps(data), do: string_out_wrap(:dump, data)

  @doc ~S"""
  Dump enumerable data into YAML formatted string as multiple documents.

  Each element can be any value that `dump/2` supports.

  ## Examples

      iex> Exyaml.dumps_all([])
      ""

      iex> Exyaml.dumps_all(["hello"])
      "---\nhello\n"
  """
  @spec dumps_all(Enumerable.t()) :: String.t()
  def dumps_all(enumerable), do: string_out_wrap(:dump_all, enumerable)

  defp in_wrap(path, fun_name, opts) when is_binary(path) do
    keys = keys_option(opts)
    source = {:file, Path.basename(path)}
    File.open!(path, [:read, :utf8], &apply(Loader, fun_name, [&1, source, keys]))
  end

  defp in_wrap(device, fun_name, opts) do
    source = {:file, if(device == :stdio, do: "<stdin>", else: "<io>")}
    apply(Loader, fun_name, [device, source, keys_option(opts)])
  end

  defp keys_option(opts) do
    case Keyword.validate!(opts, keys: :strings)[:keys] do
      keys when keys in [:strings, :existing_atoms] ->
        keys

      other ->
        raise ArgumentError,
              "invalid value for the option :keys, expected :strings or :existing_atoms, " <>
                "got: #{inspect(other)}"
    end
  end

  defp file_out_wrap(path, fun_name, data) do
    FileWriter.write(path, fn io -> apply(Dumper, fun_name, [io, data]) end)
  end

  defp string_in_wrap(fun_name, text, opts) do
    keys = keys_option(opts)
    {:ok, result} = StringIO.open(text, &apply(Loader, fun_name, [&1, :string, keys]))
    result
  end

  defp string_out_wrap(fun_name, data) do
    {:ok, result} =
      StringIO.open("", fn io ->
        apply(Dumper, fun_name, [io, data])
        {"", output} = StringIO.contents(io)
        output
      end)

    result
  end
end
