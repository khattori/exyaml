# Dumps and loads many values and reports those that do not come back unchanged.
#
#   mix run roundtrip.exs                 check the current code
#   mix run roundtrip.exs --save FILE     also save the results
#   mix run roundtrip.exs --compare FILE  also list the results that differ from FILE
#   mix run roundtrip.exs --limit N       show up to N groups in each list (default: 60)
#
# The values are the same on every run, so files of different versions can be compared.

{opts, []} =
  OptionParser.parse!(System.argv(), strict: [save: :string, compare: :string, limit: :integer])

chars =
  ["", " ", "a", "1", "0", "é", "日", "\t", "\r", "\\", "\e", "\u0085", "\u00A0", "\u2028"] ++
    ["\uFEFF" | String.graphemes("-?:,[]{}#&*!|>'\"%@`~=<.+/")]

pieces = ["", " ", "a", "\n", "\t", "\r", "#", "- ", ": ", "é", "\u0085"]

# Strings that are read as another type when they are not quoted
words =
  ~w(null Null NULL ~ true True TRUE false False FALSE yes no on off --- ... <<) ++
    for(sign <- ["", "+", "-"], inf <- ~w(.inf .Inf .INF), do: sign <> inf) ++
    ~w(.nan .NaN .NAN 0x 0o 0x1f -0x1F 0o17 +1 -1.5 1.5 1. 1e3 1.5E-3 1:30) ++
    ~w(12:34:56 12:34:56.5 2020-01-01 2020-02-30 2020-01-01T00:00:00Z) ++
    ~w(2020-01-01T00:00:00.5+09:00) ++
    ["at 12:34:56", "2020-01-01 00:00:00", "due 2020-01-01 at noon"] ++
    ["2020-01-01 09:00:00+09:00 JST Asia/Tokyo", "2020-01-01 09:00:00+09:00 JST Japan"]

# Around the limits for keys and for wrapping Base64
long =
  [String.duplicate("k", 1024), String.duplicate("k", 1025), String.duplicate("k\n", 600)] ++
    for(size <- [57, 58, 114, 115, 180, 900], do: :binary.copy(<<0>>, size))

one_line = for a <- chars, b <- chars, c <- chars, do: a <> b <> c

multi_line =
  for a <- pieces,
      b <- pieces,
      c <- pieces,
      d <- pieces,
      string = a <> b <> c <> d,
      String.contains?(string, "\n"),
      do: string

numbers =
  [0, 1, -1, 12_345_678_901_234_567_890, -12_345_678_901_234_567_890] ++
    [0.1, 1.0, -1.5, 1.0e-7, -2.5e-10, 1.0e20, 123_456.789, 5.0e-324, 1.7976931348623157e308]

dates_and_times =
  [~D[2020-01-01], ~T[12:34:56], ~T[12:34:56.050], ~T[00:00:00.000000]] ++
    [~N[2020-01-01 12:34:56], ~N[2020-01-01 12:34:56.123456]] ++
    [~U[2020-01-01 12:34:56Z], ~U[2020-01-01 12:34:56.120Z]]

# The same data is written differently depending on where it stands
positions = [
  document: & &1,
  item: &[&1],
  value: &%{"k" => &1},
  key: &%{&1 => 1},
  nested: &[%{&1 => [&1]}],
  list_key: &%{[&1] => &1},
  set: &%{"k" => MapSet.new([&1]), "z" => 1}
]

defmodule Tree do
  @scalars [nil, true, false, 0, -1, 1.5, 1.0e-7, "", "a", "true", "a: b", "a\nb", "a\n", "\n"] ++
             [" a\nb", "a\rb", :binary.copy(<<0>>, 180)]

  def random(0), do: Enum.random(@scalars)

  def random(depth) do
    case :rand.uniform(7) do
      n when n <= 2 ->
        for _ <- 1..Enum.random(1..3), do: random(depth - 1)

      n when n <= 4 ->
        for _ <- 1..Enum.random(1..3), into: %{}, do: {random(depth - 1), random(depth - 1)}

      5 ->
        for _ <- 1..Enum.random(1..3), into: MapSet.new(), do: random(depth - 1)

      6 ->
        for _ <- 1..Enum.random(1..3), do: {Enum.random(["a", "", "a\nb"]), random(depth - 1)}

      7 ->
        Enum.random([[], %{}, MapSet.new() | @scalars])
    end
  end
end

# Each value comes with a group: its position and the first character of the data
first = fn
  data when is_binary(data) -> String.first(data)
  data -> data |> inspect() |> String.first()
end

:rand.seed(:exsss, {1, 2, 3})

values =
  for data <- Enum.uniq(words ++ long ++ one_line ++ multi_line) ++ numbers ++ dates_and_times,
      {position, build} <- positions do
    {{position, first.(data)}, build.(data)}
  end ++
    for data <- Enum.uniq(words ++ long ++ one_line ++ multi_line) do
      {{:ordered_map, first.(data)}, [{data, [{data, data}]}, {"z", 1}]}
    end ++
    for _ <- 1..20_000 do
      tree = Tree.random(4)
      {{:random, first.(tree)}, tree}
    end

attempt = fn fun ->
  try do
    {:ok, fun.()}
  rescue
    error -> {:error, error.__struct__}
  catch
    kind, reason -> {kind, reason}
  end
end

results =
  values
  |> Task.async_stream(
    fn {group, value} ->
      output = attempt.(fn -> Exyaml.dumps(value) end)
      loaded = with {:ok, yaml} <- output, do: attempt.(fn -> Exyaml.loads(yaml) end)
      %{group: group, value: value, dump: output, load: loaded, ok?: loaded === {:ok, value}}
    end,
    timeout: 60_000
  )
  |> Enum.map(fn {:ok, result} -> result end)

short = fn
  {:ok, term} -> term |> inspect(printable_limit: 60) |> String.slice(0, 100)
  failure -> "failed with #{inspect(failure)}"
end

# Prints the shortest value of each group
print = fn title, list, details ->
  IO.puts("\n#{length(list)} #{title}")

  groups =
    list
    |> Enum.group_by(&elem(&1, 0).group)
    |> Enum.map(fn {group, members} ->
      {group, length(members), Enum.min_by(members, &byte_size(inspect(elem(&1, 0).value)))}
    end)
    |> Enum.sort_by(fn {_group, count, _example} -> -count end)

  limit = opts[:limit] || 60

  for {{position, first}, count, {result, _old} = example} <- Enum.take(groups, limit) do
    IO.puts("  #{position} #{inspect(first)} (#{count}), such as #{short.({:ok, result.value})}")
    for line <- details.(example), do: IO.puts("    #{line}")
  end

  if length(groups) > limit do
    IO.puts("  ... and #{length(groups) - limit} more groups (use --limit to see them)")
  end
end

failures = for result <- results, not result.ok?, do: {result, nil}

print.("of #{length(results)} values are not loaded back unchanged", failures, fn {result, _} ->
  ["dump: #{short.(result.dump)}", "load: #{short.(result.load)}"]
end)

if path = opts[:save], do: File.write!(path, :erlang.term_to_binary(results))

if path = opts[:compare] do
  old_results = path |> File.read!() |> :erlang.binary_to_term()

  if Enum.map(old_results, & &1.value) !== Enum.map(results, & &1.value),
    do: raise("#{path} was saved with other values")

  # "!=" would treat 0 and 0.0 as the same
  changed =
    for {new, old} <- Enum.zip(results, old_results),
        {new.dump, new.load} !== {old.dump, old.load},
        do: {new, old}

  IO.puts("\n#{length(changed)} results differ from #{path}")

  for {title, old_ok?, new_ok?} <- [
        {"NEWLY BROKEN: loaded back unchanged before, but not now", true, false},
        {"still broken, with another result", false, false},
        {"fixed: loaded back unchanged now, but not before", false, true},
        {"only the output changed: loaded back unchanged before and now", true, true}
      ] do
    list = for {new, old} <- changed, old.ok? == old_ok?, new.ok? == new_ok?, do: {new, old}

    print.(title, list, fn {new, old} ->
      for key <- [:dump, :load],
          new[key] !== old[key],
          do: "#{key}: #{short.(old[key])} -> #{short.(new[key])}"
    end)
  end
end

if failures != [], do: System.halt(1)
