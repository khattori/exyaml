defmodule Exyaml.MixProject do
  use Mix.Project

  @version "0.10.0"
  @source_url "https://github.com/khattori/exyaml"

  @description """
  Exyaml is a YAML parser and emitter for Elixir. It provides functions to parse YAML strings
  into Elixir data structures and to emit Elixir data structures as YAML strings.
  Exyaml is built on top of the yamerl library, which is a pure Erlang implementation
  of a YAML parser and emitter.
  """
  def project do
    [
      app: :exyaml,
      description: @description,
      version: @version,
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      aliases: aliases(),
      test_coverage: [tool: ExCoveralls],
      package: package(),
      docs: docs(),
      versioning: versioning()
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger]
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      # {:dep_from_hexpm, "~> 0.3.0"},
      # {:dep_from_git, git: "https://github.com/elixir-lang/my_dep.git", tag: "0.1.0"}
      {:yamerl, "~> 0.10.0"},
      {:excoveralls, "~> 0.18.5", only: :test},
      {:ex_doc, "~> 0.40.1", only: :dev, runtime: false},
      {:mix_version, "~> 2.4.0", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:tidewave, "~> 0.9.2", only: :dev},
      {:bandit, "~> 1.16", only: :dev}
    ]
  end

  # "mix tidewave" starts the Tidewave MCP server at http://localhost:4000/tidewave/mcp
  defp aliases do
    [
      tidewave:
        "run --no-halt -e 'Agent.start(fn -> Bandit.start_link(plug: Tidewave, ip: :loopback, port: 4000) end)'"
    ]
  end

  defp docs do
    [
      main: "readme",
      source_url: @source_url,
      source_ref: "v#{@version}",
      extras: [
        "README.md",
        "guides/getting-started.md",
        "guides/data-types.md",
        "guides/files-and-errors.md",
        "guides/limitations.md",
        "CHANGELOG.md"
      ],
      groups_for_extras: [Guides: ~r{^guides/}]
    ]
  end

  defp package do
    [
      files: ~w(lib guides .formatter.exs mix.exs README.md LICENSE CHANGELOG.md),
      maintainers: ["Kenta Hattori"],
      licenses: ["MIT"],
      links: %{"Github" => @source_url}
    ]
  end

  defp versioning do
    [
      annotate: true,
      annotation: "new version %s",
      commit_msg: "new version %s",
      tag_prefix: "v"
    ]
  end
end
