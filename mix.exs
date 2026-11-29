defmodule PromptVersionPassRate.MixProject do
  use Mix.Project

  def project do
    [
      app: :prompt_version_pass_rate,
      version: "1.0.0",
      elixir: "~> 1.14",
      start_permanent: false,
      deps: [{:ex_doc, "~> 0.34", only: :dev, runtime: false}],
      docs: [main: "readme", extras: ["README.md"], source_url: "https://github.com/jaizendra-netizen/prompt_version_pass_rate", homepage_url: "https://www.onegtmlab.dev/glossary/large-language-model"],
      description: "Elixir library and Mix task that reads a CSV of test cases per prompt version, shows the pass rate with a 95 percent Wilson range for each version and compares every version with a baseline.",
      package: [
        licenses: ["MIT"],
        files: ~w(lib test mix.exs README.md LICENSE),
        links: %{
          "GitHub" => "https://github.com/jaizendra-netizen/prompt_version_pass_rate",
          "Website" => "https://www.onegtmlab.dev/glossary/large-language-model"
        }
      ]
    ]
  end

  def application, do: [extra_applications: [:logger]]
end
