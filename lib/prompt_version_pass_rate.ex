defmodule PromptVersionPassRate do
  @moduledoc """
  Pass rate per prompt version, with a 95 percent Wilson score range, and a comparison
  with a baseline version.

  Input is a CSV with the columns `case_id`, `version` (a label such as v1) and `passed`
  (`yes` or `no`, any case: whether the output passed YOUR check). Extra columns are ignored.
  A `(case_id, version)` pair may appear only once. Version labels are compared as written
  (after trimming), so `v1` and `V1` are two versions.

  The Wilson score range for `k` passes out of `n` cases, with `p = k / n` and `z = 1.96`
  (fixed), is

      centre = (p + z^2 / (2n)) / (1 + z^2 / n)
      half   = z * sqrt(p (1 - p) / n + z^2 / (4 n^2)) / (1 + z^2 / n)
      range  = centre - half  to  centre + half

  Pass rates and differences are exact (integer arithmetic, rounded half up to 1 decimal).
  The Wilson ends are computed in floating point and rounded to 1 decimal. Two ranges
  "overlap" when, on the 1-decimal ends as printed, each one starts at or below the point
  where the other ends. The tool decides nothing: a small number of cases cannot support
  a conclusion.
  """

  @required ["case_id", "version", "passed"]
  @z 1.96

  @type row :: %{case_id: String.t(), version: String.t(), passed: boolean()}

  @doc "Parse the CSV text into a list of rows."
  @spec parse(String.t()) :: {:ok, [row]} | {:error, String.t()}
  def parse(text) do
    lines =
      text
      |> String.replace_prefix("﻿", "")
      |> String.split(~r/\r?\n/)
      |> Enum.with_index(1)
      |> Enum.reject(fn {l, _} -> String.trim(l) == "" end)

    case lines do
      [] ->
        {:error, "empty input"}

      [{header, _} | rows] ->
        cols = header |> split_row() |> Enum.map(&String.downcase/1)
        missing = Enum.reject(@required, &(&1 in cols))

        if missing != [] do
          {:error, "missing column(s): #{Enum.join(missing, ", ")} (columns needed: #{Enum.join(@required, ", ")})"}
        else
          idx = Map.new(@required, fn c -> {c, Enum.find_index(cols, &(&1 == c))} end)
          build(rows, length(cols), idx)
        end
    end
  end

  defp build(rows, ncols, idx) do
    result =
      Enum.reduce_while(rows, {:ok, [], MapSet.new()}, fn {row, line}, {:ok, acc, seen} ->
        fields = split_row(row)
        case_id = fields |> Enum.at(idx["case_id"], "")
        version = fields |> Enum.at(idx["version"], "")

        cond do
          length(fields) != ncols ->
            {:halt, {:error, "line #{line}: expected #{ncols} fields, found #{length(fields)}"}}

          case_id == "" ->
            {:halt, {:error, "line #{line}: case_id is empty"}}

          version == "" ->
            {:halt, {:error, "line #{line}: version is empty"}}

          MapSet.member?(seen, {case_id, version}) ->
            {:halt, {:error, "line #{line}: case #{inspect(case_id)} appears more than once for version #{inspect(version)}"}}

          true ->
            case passed(Enum.at(fields, idx["passed"])) do
              {:ok, p} ->
                {:cont, {:ok, [%{case_id: case_id, version: version, passed: p} | acc], MapSet.put(seen, {case_id, version})}}

              :error ->
                {:halt, {:error, "line #{line}: passed must be yes or no, got #{inspect(Enum.at(fields, idx["passed"]))}"}}
            end
        end
      end)

    case result do
      {:ok, [], _} -> {:error, "no case rows"}
      {:ok, acc, _} -> {:ok, Enum.reverse(acc)}
      {:error, _} = err -> err
    end
  end

  defp passed(value) do
    case String.downcase(value) do
      "yes" -> {:ok, true}
      "no" -> {:ok, false}
      _ -> :error
    end
  end

  @doc """
  95 percent Wilson score range for `k` passes out of `n` cases (`n > 0`), as
  `{low, high}` in percent, floats clamped to 0 and 100.
  """
  @spec wilson(non_neg_integer(), pos_integer()) :: {float(), float()}
  def wilson(k, n) when n > 0 do
    p = k / n
    z2 = @z * @z
    denom = 1 + z2 / n
    centre = (p + z2 / (2 * n)) / denom
    half = @z * :math.sqrt(p * (1 - p) / n + z2 / (4 * n * n)) / denom
    {clamp((centre - half) * 100), clamp((centre + half) * 100)}
  end

  defp clamp(v), do: v |> max(0.0) |> min(100.0)

  @doc """
  Per-version summary sorted by label: `version`, `cases`, `passed`, and the Wilson ends
  `low` and `high` in tenths of a percent (integers).
  """
  @spec summarize([row]) :: [map()]
  def summarize(rows) do
    rows
    |> Enum.group_by(& &1.version)
    |> Enum.sort()
    |> Enum.map(fn {version, rs} ->
      n = length(rs)
      k = Enum.count(rs, & &1.passed)
      {lo, hi} = wilson(k, n)
      %{version: version, cases: n, passed: k, low: round(lo * 10), high: round(hi * 10)}
    end)
  end

  @doc "True when two summaries' 1-decimal Wilson ranges overlap."
  @spec overlap?(map(), map()) :: boolean()
  def overlap?(a, b), do: a.low <= b.high and b.low <= a.high

  @doc """
  Divide `num / den * mult` exactly (non-negative integers) and format with `decimals`
  places, rounding half up. Returns `"n/a"` when `den` is zero.
  """
  @spec ratio(non_neg_integer(), non_neg_integer(), pos_integer(), non_neg_integer()) :: String.t()
  def ratio(_num, 0, _mult, _decimals), do: "n/a"

  def ratio(num, den, mult, decimals) do
    scale = Integer.pow(10, decimals)
    n = num * mult * scale
    rounded = div(n * 2 + den, 2 * den)
    digits = rounded |> Integer.to_string() |> String.pad_leading(decimals + 1, "0")

    if decimals == 0 do
      digits
    else
      {int, frac} = String.split_at(digits, -decimals)
      int <> "." <> frac
    end
  end

  @doc "Signed difference in percentage points, version minus baseline, exact, 1 decimal."
  @spec difference(map(), map()) :: String.t()
  def difference(v, b) do
    num = v.passed * b.cases - b.passed * v.cases
    text = ratio(abs(num), v.cases * b.cases, 100, 1)

    cond do
      text == "0.0" -> "0.0"
      num > 0 -> "+" <> text
      true -> "-" <> text
    end
  end

  @doc """
  Printable report. `baseline` must be a version present in the rows, otherwise
  `{:error, message}` is returned.
  """
  @spec render([row], String.t() | nil) :: {:ok, String.t()} | {:error, String.t()}
  def render(rows, baseline) do
    summary = summarize(rows)
    base = baseline && Enum.find(summary, &(&1.version == baseline))

    cond do
      baseline == nil or baseline == "" ->
        {:error, "missing --baseline LABEL (a version present in the file)"}

      base == nil ->
        {:error, "unknown baseline #{inspect(baseline)}; versions in the file: #{Enum.map_join(summary, ", ", & &1.version)}"}

      true ->
        header = ["version", "cases", "passed", "pass rate %", "95% range %"]

        body =
          Enum.map(summary, fn s ->
            [s.version, Integer.to_string(s.cases), Integer.to_string(s.passed), ratio(s.passed, s.cases, 100, 1), tenths(s.low) <> " to " <> tenths(s.high)]
          end)

        table = table([header | body], [:left, :right, :right, :right, :right])

        others =
          summary
          |> Enum.reject(&(&1.version == baseline))
          |> Enum.map(fn s ->
            verdict = if overlap?(s, base), do: "ranges overlap: the file cannot tell them apart", else: "ranges do not overlap"
            "#{s.version}: #{difference(s, base)} points, #{verdict}"
          end)

        lines =
          ["cases read: #{length(rows)}", "baseline: #{baseline}", ""] ++
            table ++
            ["", "difference in pass rate against baseline #{baseline} (percentage points)"] ++
            if(others == [], do: ["no other version in the file"], else: others)

        {:ok, Enum.join(lines, "\n") <> "\n"}
    end
  end

  defp tenths(t) do
    s = t |> Integer.to_string() |> String.pad_leading(2, "0")
    {int, frac} = String.split_at(s, -1)
    int <> "." <> frac
  end

  defp table(rows, aligns) do
    widths =
      rows
      |> Enum.zip_with(& &1)
      |> Enum.map(fn col -> col |> Enum.map(&String.length/1) |> Enum.max() end)

    Enum.map(rows, fn row ->
      [row, widths, aligns]
      |> Enum.zip_with(fn [cell, w, a] -> if a == :left, do: String.pad_trailing(cell, w), else: String.pad_leading(cell, w) end)
      |> Enum.join("  ")
      |> String.trim_trailing()
    end)
  end

  # Comma split that honours double-quoted fields.
  defp split_row(row) do
    row
    |> String.graphemes()
    |> Enum.reduce({[""], false}, fn
      "\"", {[cur | rest], q} -> {[cur | rest], not q}
      ",", {[cur | rest], false} -> {["", cur | rest], false}
      ch, {[cur | rest], q} -> {[cur <> ch | rest], q}
    end)
    |> elem(0)
    |> Enum.reverse()
    |> Enum.map(&String.trim/1)
  end
end
