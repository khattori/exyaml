# Dumps and loads many values and reports those that do not come back unchanged.
#
#   mix run roundtrip.exs                 check the current code
#   mix run roundtrip.exs --save FILE     also save the output of every value
#   mix run roundtrip.exs --compare FILE  also list the output that differs from FILE
#
# The values are the same on every run, so files of different versions can be compared.

{opts, []} = OptionParser.parse!(System.argv(), strict: [save: :string, compare: :string])

chars =
  ["", " ", "a", "1", "0", "é", "日", "\t", "\\", "\e", "\u0085", "\u00A0", "\u2028", "\uFEFF"] ++
    String.graphemes("-?:,[]{}#&*!|>'\"%@`~=<.+/")

pieces = ["", " ", "a", "\n", "\t", "\r", "#", "- ", ": ", "é", "\u0085"]

words =
  ~w(null Null NULL true True yes no on off .inf .nan --- ... 0x1f 0o17 1e3 1.5 1:30 2020-01-01 <<) ++
    ["due 2020-01-01 at noon", String.duplicate("k", 1024), String.duplicate("k", 1025)]

one_line = for a <- chars, b <- chars, c <- chars, do: a <> b <> c

multi_line =
  for a <- pieces,
      b <- pieces,
      c <- pieces,
      d <- pieces,
      string = a <> b <> c <> d,
      String.contains?(string, "\n"),
      do: string

strings = Enum.uniq(words ++ one_line ++ multi_line)

# Strings behave differently as a document, an item, a value and a key
in_positions =
  Enum.flat_map(strings, &[&1, [&1], %{"k" => &1}, %{&1 => 1}, [%{&1 => [&1]}], %{[&1] => &1}])

defmodule Tree do
  @scalars [nil, true, false, 0, -1, 1.5, "", "a", "true", "a: b", "a\nb", "a\n", "\n", " a\nb"]

  def random(0), do: Enum.random(@scalars)

  def random(depth) do
    case :rand.uniform(5) do
      n when n <= 2 ->
        for _ <- 1..Enum.random(1..3), do: random(depth - 1)

      n when n <= 4 ->
        for _ <- 1..Enum.random(1..3), into: %{}, do: {random(depth - 1), random(depth - 1)}

      5 ->
        Enum.random([[], %{} | @scalars])
    end
  end
end

:rand.seed(:exsss, {1, 2, 3})
values = in_positions ++ for(_ <- 1..20_000, do: Tree.random(4))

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
    fn value ->
      output = attempt.(fn -> Exyaml.dumps(value) end)
      loaded = with {:ok, yaml} <- output, do: attempt.(fn -> Exyaml.loads(yaml) end)
      {value, output, loaded, loaded === {:ok, value}}
    end,
    timeout: 60_000
  )
  |> Enum.map(fn {:ok, result} -> result end)

short = fn term -> term |> inspect(printable_limit: 60) |> String.slice(0, 100) end
# One short example for each kind of brackets and first character
examples = fn list ->
  list
  |> Enum.sort_by(&byte_size(inspect(elem(&1, 0))))
  |> Enum.uniq_by(&Regex.run(~r/^[\[%{]*"?(?:\\.|.)/su, inspect(elem(&1, 0))))
  |> Enum.take(60)
end

failures = Enum.reject(results, &elem(&1, 3))
IO.puts("#{length(results)} values, #{length(failures)} not loaded back unchanged")

for {value, output, loaded, _} <- examples.(failures) do
  IO.puts("  #{short.(value)}\n    dump: #{short.(output)}\n    load: #{short.(loaded)}")
end

if path = opts[:save], do: File.write!(path, :erlang.term_to_binary(results))

if path = opts[:compare] do
  old = path |> File.read!() |> :erlang.binary_to_term()
  if Enum.map(old, &elem(&1, 0)) != values, do: raise("#{path} was saved with other values")

  changed =
    for {{value, before, _, ok?}, {_, now, _, _}} <- Enum.zip(old, results),
        before != now,
        do: {value, before, now, ok?}

  {harmless, fixed} = Enum.split_with(changed, &elem(&1, 3))
  IO.puts("\n#{length(changed)} outputs differ from #{path}")

  for {title, list} <- [
        {"already loaded back unchanged before", harmless},
        {"did not load back unchanged before", fixed}
      ] do
    IO.puts("\n#{length(list)} #{title}:")

    for {v, a, b, _} <- examples.(list),
        do: IO.puts("  #{short.(v)}: #{short.(a)} -> #{short.(b)}")
  end
end

if failures != [], do: System.halt(1)
