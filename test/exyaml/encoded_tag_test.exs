defmodule Exyaml.EncodedTagTest do
  use ExUnit.Case, async: true

  # every character as "%74", with upper and lower case digits
  defp encode(text, case \\ :upper) do
    for <<byte <- text>>, into: "", do: "%" <> Base.encode16(<<byte>>, case: case)
  end

  @values [
    {"str", "1", "1"},
    {"int", "12", 12},
    {"float", "1", 1.0},
    {"bool", "true", true},
    {"null", "~", nil},
    {"binary", "aGk=", "hi"},
    {"seq", "[a]", ["a"]},
    {"map", "{a: 1}", %{"a" => 1}},
    {"set", "{a}", MapSet.new(["a"])},
    {"omap", "[a: 1]", [{"a", 1}]}
  ]

  test "characters in a tag can be written as %74" do
    for {name, yaml, value} <- @values, encoded <- [encode(name), encode(name, :lower)] do
      assert Exyaml.loads("!!#{name} #{yaml}") == value
      assert Exyaml.loads("!!#{encoded} #{yaml}") == value
      assert Exyaml.loads("!<tag:yaml.org,2002:#{encoded}> #{yaml}") == value
      assert Exyaml.loads("!<tag:#{encode("yaml.org,2002:")}#{encoded}> #{yaml}") == value
      assert Exyaml.loads("- !!#{encoded} #{yaml}\n- b") == [value, "b"]
      assert Exyaml.loads("a: !!#{encoded} &x #{yaml}\nb: *x") == %{"a" => value, "b" => value}
      assert Exyaml.loads("[!!#{encoded} #{yaml}]") == [value]
    end

    assert Exyaml.loads("!!s%74r a: !!s%74r\nb: !!s%74r 1") == %{"a" => "", "b" => "1"}
    assert Exyaml.loads("!!s%74r |\n  a\n") == "a\n"
    assert Exyaml.loads("!!se%71\n- a") == ["a"]
  end

  test "characters in the prefix and the tag can be encoded with %TAG" do
    for handle <- ["!", "!!", "!e!"] do
      for prefix <- [
            "tag:yaml.org,2002:",
            "tag:yaml%2Eorg,2002:",
            "tag:#{encode("yaml.org,2002:")}"
          ],
          name <- ["str", "s%74r", encode("str")] do
        assert Exyaml.loads("%TAG #{handle} #{prefix}\n---\n#{handle}#{name} 1") == "1"
      end
    end
  end

  test "a tag that is not supported is shown as it is written" do
    for tag <- ["s%7", "s%ZZ", "str%", "s%2574r", "str%00", "%FF", "f%6fo", "%0A"] do
      error = assert_raise Exyaml.ParseError, fn -> Exyaml.loads("a: 1\nb: !!#{tag} 1") end
      message = ~s(Tag "tag:yaml.org,2002:#{tag}" unrecognized by any module: line 2, col 4)
      assert Exception.message(error) == message
    end

    # a local tag, and not "!!str"
    assert_raise Exyaml.ParseError, ~r/Tag "!%21str" unrecognized/, fn ->
      Exyaml.loads("!%21str 1")
    end
  end

  test "invalid values have the same errors as with the plain tag" do
    for {plain, encoded, yaml} <- [
          {"bool", "b%6Fol", "x"},
          {"null", "nul%6C", "[a]"},
          {"float", "flo%61t", "x"},
          {"int", "%69nt", "x"},
          {"str", "s%74r", "[a]"},
          {"seq", "s%65q", "{a: 1}"},
          {"set", "s%65t", "[a]"},
          {"omap", "om%61p", "[a]"}
        ] do
      error = catch_error(Exyaml.loads("- !!#{plain}\n  #{yaml}"))
      assert %Exyaml.ParseError{line: 2} = error
      assert catch_error(Exyaml.loads("- !!#{encoded}\n  #{yaml}")) == error
    end
  end
end
