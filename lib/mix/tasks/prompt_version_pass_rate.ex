defmodule Mix.Tasks.PromptVersionPassRate do
  @shortdoc "Pass rate and Wilson range per prompt version, against a baseline"
  @moduledoc """
  Usage: `mix prompt_version_pass_rate cases.csv --baseline v1`

  CSV columns: case_id, version, passed (yes or no). `--baseline` is required and must be
  a version label present in the file. The tool decides nothing: a small number of cases
  cannot support a conclusion.
  Background: https://www.onegtmlab.dev/glossary/large-language-model
  """
  use Mix.Task

  @usage "usage: mix prompt_version_pass_rate cases.csv --baseline LABEL"

  @impl true
  def run(args) do
    {opts, files, invalid} = OptionParser.parse(args, strict: [baseline: :string])

    if invalid != [] do
      {name, value} = hd(invalid)
      shown = if value == nil, do: name, else: "#{name} #{value}"
      Mix.raise("error: bad option #{inspect(shown)}; #{@usage}")
    end

    case files do
      [file] ->
        with {:ok, text} <- read(file),
             {:ok, rows} <- PromptVersionPassRate.parse(text),
             {:ok, report} <- PromptVersionPassRate.render(rows, opts |> Keyword.get(:baseline) |> trim()) do
          Mix.shell().info(String.trim_trailing(report))
        else
          {:error, reason} -> Mix.raise("error: #{reason}")
        end

      _ ->
        Mix.raise(@usage)
    end
  end

  defp trim(nil), do: nil
  defp trim(s), do: String.trim(s)

  defp read(file) do
    case File.read(file) do
      {:ok, text} -> {:ok, text}
      {:error, reason} -> {:error, "cannot read #{file}: #{:file.format_error(reason)}"}
    end
  end
end
