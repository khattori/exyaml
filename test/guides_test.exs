defmodule Exyaml.GuidesTest do
  use ExUnit.Case, async: true

  # READMEとガイドの例が、実際の動作と合っていることを確かめる
  doctest_file("README.md")

  for path <- Path.wildcard("guides/*.md") do
    doctest_file(path)
  end
end
