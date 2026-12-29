defmodule Exyaml.TimestampTest do
  # not async: a test changes the settings of yamerl
  use ExUnit.Case

  @jst %DateTime{
    year: 2020,
    month: 1,
    day: 1,
    hour: 9,
    minute: 0,
    second: 0,
    microsecond: {0, 0},
    utc_offset: 32_400,
    std_offset: 0,
    zone_abbr: "JST",
    time_zone: "Asia/Tokyo"
  }

  describe "loading" do
    for {yaml, expected} <- [
          {"2020-01-01", ~D[2020-01-01]},
          {"12:34:56", ~T[12:34:56]},
          {"12:34:56.050", ~T[12:34:56.050]},
          {"2020-01-01 12:34:56", ~N[2020-01-01 12:34:56]},
          {"2020-01-01T12:34:56.5", ~N[2020-01-01 12:34:56.5]},
          {"2020-01-01T12:34:56Z", ~U[2020-01-01 12:34:56Z]},
          {"2020-01-01t12:34:56.120z", ~U[2020-01-01 12:34:56.120Z]},
          {"2020-01-01 \t 12:34:56 Z", ~U[2020-01-01 12:34:56Z]},
          {"2020-01-01T09:00:00+09:00", ~U[2020-01-01 00:00:00Z]},
          {"2020-01-01T09:00:00+0900", ~U[2020-01-01 00:00:00Z]},
          {"2020-01-01 09:00:00 +9", ~U[2020-01-01 00:00:00Z]},
          {"2020-01-01 09:00:00 -5:30", ~U[2020-01-01 14:30:00Z]},
          {"2020-01-01T09:00:00-00:00", ~U[2020-01-01 09:00:00Z]},
          # written by Exyaml 0.3.0 or earlier
          {"2020-01-01 09:00:00+09:00 JST Asia/Tokyo", ~U[2020-01-01 00:00:00Z]},
          {"2020-07-01 09:00:00.120-03:00 -03 America/Argentina/Buenos_Aires",
           ~U[2020-07-01 12:00:00.120Z]},
          {"2020-01-01 09:00:00+09:00 JST Japan", ~U[2020-01-01 00:00:00Z]},
          {"2020-01-01 09:00:00+01:00 CET CET", ~U[2020-01-01 08:00:00Z]},
          {"2020-01-01 09:00:00.5-05:00 EST EST5EDT", ~U[2020-01-01 14:00:00.5Z]},
          {"2020-01-01 09:00:00+00:00 GMT GMT+0", ~U[2020-01-01 09:00:00Z]},
          # digits after microseconds are dropped
          {"2020-01-01T12:34:56.1234567Z", ~U[2020-01-01 12:34:56.123456Z]}
        ] do
      test "#{inspect(yaml)} is a date or time" do
        expected = unquote(Macro.escape(expected))
        assert Exyaml.loads(unquote(yaml)) === expected

        assert Exyaml.loads("k: [#{unquote(yaml)}]\n#{unquote(yaml)}: 1") === %{
                 "k" => [expected],
                 expected => 1
               }
      end
    end

    for text <- [
          # merely contain a date or time
          "due 2020-01-01 at noon",
          "due at 12:34:56",
          "log-2020-01-01.txt",
          "2020-01-01-draft",
          "2020-01-01T12:34:56Zulu",
          "12020-01-012",
          "-0001-01-01",
          "2020-01-01 09:00:00+09:00 meeting start",
          "2020-01-01 09:00:00+09:00 JST Meeting",
          "2020-01-01 09:00:00+09:00 JST Japan trip",
          "2020-01-01 09:00:00 JST Asia/Tokyo",
          # the seconds of the offset are missing
          "1880-01-01 10:00:00+09:18 LMT Asia/Tokyo",
          "1880-01-01 10:00:00+09:18 LMT Japan",
          # do not exist
          "2020-99-99",
          "2020-02-30",
          "25:61:61",
          "2020-01-01 24:00:00",
          "2016-12-31T23:59:60Z",
          "2020-01-01T00:00:00+25:00",
          # outside the four-digit years after the conversion to UTC
          "0000-01-01T00:00:00+09:00",
          "9999-12-31T23:59:59-09:00"
        ] do
      test "#{inspect(text)} is a string" do
        assert Exyaml.loads(unquote(text)) == unquote(text)
        assert Exyaml.loads("k: #{unquote(text)}") == %{"k" => unquote(text)}
      end
    end

    test "quoted and tagged text is a string" do
      assert Exyaml.loads("['2020-01-01', \"12:34:56\", !!str 2020-01-01]") ==
               ["2020-01-01", "12:34:56", "2020-01-01"]
    end

    test "does not change the settings of yamerl" do
      Exyaml.loads("2020-01-01")
      assert Application.fetch_env!(:yamerl, :node_mods) == []
    end

    test "does not depend on whether yamerl_node_timestamp is enabled for yamerl" do
      Application.put_env(:yamerl, :node_mods, [:yamerl_node_timestamp])
      on_exit(fn -> Application.put_env(:yamerl, :node_mods, []) end)

      for text <- ["due 2020-01-01 at noon", "at 12:34:56", "2020-02-30", "log-2020-01-01.txt"] do
        assert Exyaml.loads(text) == text
        assert Exyaml.loads("- #{text}: [#{text}]") == [%{text => [text]}]
      end

      assert Exyaml.loads("[2020-01-01, 12:34:56.5, 12, a, null, true]") ==
               [~D[2020-01-01], ~T[12:34:56.5], 12, "a", nil, true]
    end
  end

  describe "round-trip" do
    for value <- [
          ~D[2020-01-01],
          ~T[12:34:56],
          ~T[12:34:56.050],
          ~T[12:34:56.000000],
          ~N[2020-01-01 12:34:56],
          ~N[2020-01-01 12:34:56.123456],
          ~U[2020-01-01 12:34:56Z],
          ~U[2020-01-01 12:34:56.120Z]
        ] do
      test "#{inspect(value)}, and its text as a string" do
        value = unquote(Macro.escape(value))

        for item <- [value, to_string(value)],
            data <- [item, [item], %{"k" => item}, %{item => 1}, %{[item] => [item]}] do
          assert data |> Exyaml.dumps() |> Exyaml.loads() === data
        end
      end
    end

    test "a DateTime in another time zone comes back as the same time in UTC" do
      assert Exyaml.dumps(@jst) == "2020-01-01 09:00:00+09:00\n"
      assert @jst |> Exyaml.dumps() |> Exyaml.loads() === ~U[2020-01-01 00:00:00Z]

      assert Exyaml.loads(Exyaml.dumps(%{@jst => @jst})) |> Map.keys() == [
               ~U[2020-01-01 00:00:00Z]
             ]
    end

    test "an offset with seconds is written in UTC" do
      # YAML has no notation for such offsets
      lmt = %{@jst | utc_offset: 33_539, zone_abbr: "LMT"}
      assert Exyaml.dumps(lmt) == "2019-12-31 23:41:01Z\n"
    end
  end

  test "the output for UTC and for text that contains a date is unchanged" do
    assert Exyaml.dumps(~U[2020-01-01 12:34:56.120Z]) == "2020-01-01 12:34:56.120Z\n"
    assert Exyaml.dumps("due 2020-01-01 at noon") == "'due 2020-01-01 at noon'\n"
    assert Exyaml.dumps("due at 12:34:56.5") == "due at 12:34:56.5\n"
  end
end
