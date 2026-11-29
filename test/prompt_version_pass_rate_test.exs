defmodule PromptVersionPassRateTest do
  use ExUnit.Case

  import ExUnit.CaptureIO

  defp rows!(csv) do
    {:ok, rows} = PromptVersionPassRate.parse(csv)
    rows
  end

  test "wilson range matches hand-worked numbers (z = 1.96)" do
    # k=12, n=20: p=0.6, centre 0.58392, half 0.19731 -> 38.7 to 78.1
    {lo, hi} = PromptVersionPassRate.wilson(12, 20)
    assert Float.round(lo, 1) == 38.7
    assert Float.round(hi, 1) == 78.1
    # k=6, n=20: p=0.3, centre 0.33222, half 0.18675 -> 14.5 to 51.9
    {lo, hi} = PromptVersionPassRate.wilson(6, 20)
    assert Float.round(lo, 1) == 14.5
    assert Float.round(hi, 1) == 51.9
    # k=16, n=20: 58.4 to 91.9
    {lo, hi} = PromptVersionPassRate.wilson(16, 20)
    assert Float.round(lo, 1) == 58.4
    assert Float.round(hi, 1) == 91.9
    # k=5, n=10: 23.7 to 76.3
    {lo, hi} = PromptVersionPassRate.wilson(5, 10)
    assert Float.round(lo, 1) == 23.7
    assert Float.round(hi, 1) == 76.3
  end

  test "wilson stays inside 0 and 100 at the extremes" do
    {lo, hi} = PromptVersionPassRate.wilson(10, 10)
    assert hi == 100.0 and lo > 60.0 and lo < 80.0
    {lo, hi} = PromptVersionPassRate.wilson(0, 10)
    assert lo == 0.0 and hi > 20.0 and hi < 40.0
  end

  test "ratio is exact, rounds half up and gives n/a for a zero denominator" do
    assert PromptVersionPassRate.ratio(6, 20, 100, 1) == "30.0"
    assert PromptVersionPassRate.ratio(1, 8, 100, 1) == "12.5"
    assert PromptVersionPassRate.ratio(1, 16, 100, 1) == "6.3"
    assert PromptVersionPassRate.ratio(2, 3, 100, 1) == "66.7"
    assert PromptVersionPassRate.ratio(0, 5, 100, 1) == "0.0"
    assert PromptVersionPassRate.ratio(3, 0, 100, 1) == "n/a"
  end

  test "sample.csv numbers shown in the README (hand-checked)" do
    rows = rows!(File.read!("sample.csv"))
    assert length(rows) == 50
    [v1, v2, v3] = PromptVersionPassRate.summarize(rows)
    # v1: case_01 to case_06 pass -> 6 of 20 = 30.0 %
    assert {v1.version, v1.cases, v1.passed, v1.low, v1.high} == {"v1", 20, 6, 145, 519}
    # v2: every case passes except 05, 10, 15, 20 -> 16 of 20 = 80.0 %
    assert {v2.version, v2.cases, v2.passed, v2.low, v2.high} == {"v2", 20, 16, 584, 919}
    # v3: case_01 to case_05 pass of 10 -> 5 of 10 = 50.0 %
    assert {v3.version, v3.cases, v3.passed, v3.low, v3.high} == {"v3", 10, 5, 237, 763}
    # v2 minus v1 = 80.0 - 30.0 = +50.0 points; v3 minus v1 = 50.0 - 30.0 = +20.0 points
    assert PromptVersionPassRate.difference(v2, v1) == "+50.0"
    assert PromptVersionPassRate.difference(v3, v1) == "+20.0"
    assert PromptVersionPassRate.difference(v1, v2) == "-50.0"
    # 58.4 > 51.9 -> v2 and v1 do not overlap; 23.7 <= 51.9 -> v3 and v1 overlap
    refute PromptVersionPassRate.overlap?(v2, v1)
    assert PromptVersionPassRate.overlap?(v3, v1)

    {:ok, out} = PromptVersionPassRate.render(rows, "v1")
    assert out =~ "cases read: 50"
    assert out =~ ~r/v1\s+20\s+6\s+30\.0\s+14\.5 to 51\.9/
    assert out =~ ~r/v2\s+20\s+16\s+80\.0\s+58\.4 to 91\.9/
    assert out =~ ~r/v3\s+10\s+5\s+50\.0\s+23\.7 to 76\.3/
    assert out =~ "v2: +50.0 points, ranges do not overlap"
    assert out =~ "v3: +20.0 points, ranges overlap: the file cannot tell them apart"
  end

  test "difference is exact and signed, and 0.0 has no sign" do
    a = %{cases: 3, passed: 1}
    b = %{cases: 3, passed: 1}
    assert PromptVersionPassRate.difference(a, b) == "0.0"
    # 2/3 minus 1/3 = 33.3 points
    assert PromptVersionPassRate.difference(%{cases: 3, passed: 2}, a) == "+33.3"
    assert PromptVersionPassRate.difference(a, %{cases: 3, passed: 2}) == "-33.3"
  end

  test "versions are sorted by label and the baseline can be any of them" do
    rows = rows!("case_id,version,passed\n1,v2,yes\n1,v10,no\n1,v1,yes\n")
    {:ok, out} = PromptVersionPassRate.render(rows, "v2")
    positions = for l <- ["v1 ", "v10 ", "v2 "], do: :binary.match(out, l) |> elem(0)
    assert positions == Enum.sort(positions)
  end

  test "passed is yes or no in any case and extra columns are ignored" do
    [a, b] = rows!("Note,PASSED,Version,Case_ID\nx,YES,v1,c1\ny, No ,v1,c2\n")
    assert a == %{case_id: "c1", version: "v1", passed: true}
    assert b == %{case_id: "c2", version: "v1", passed: false}
  end

  test "a lone version has nothing to compare" do
    {:ok, out} = PromptVersionPassRate.render(rows!("case_id,version,passed\n1,v1,yes\n"), "v1")
    assert out =~ "no other version in the file"
  end

  test "bad input gives clear errors" do
    assert {:error, "empty input"} = PromptVersionPassRate.parse("")
    assert {:error, "missing column(s): passed" <> _} = PromptVersionPassRate.parse("case_id,version\n1,v1\n")
    assert {:error, "no case rows"} = PromptVersionPassRate.parse("case_id,version,passed\n")
    assert {:error, "line 3: passed must be yes or no, got \"maybe\""} = PromptVersionPassRate.parse("case_id,version,passed\n1,v1,yes\n2,v1,maybe\n")
    assert {:error, "line 2: passed must be yes or no, got \"\""} = PromptVersionPassRate.parse("case_id,version,passed\n1,v1,\n")
    assert {:error, "line 2: case_id is empty"} = PromptVersionPassRate.parse("case_id,version,passed\n,v1,yes\n")
    assert {:error, "line 2: version is empty"} = PromptVersionPassRate.parse("case_id,version,passed\n1,,yes\n")
    assert {:error, "line 2: expected 3 fields, found 2"} = PromptVersionPassRate.parse("case_id,version,passed\n1,v1\n")

    assert {:error, "line 3: case \"1\" appears more than once for version \"v1\""} =
             PromptVersionPassRate.parse("case_id,version,passed\n1,v1,yes\n1,v1,no\n")

    # the same case in two versions is fine
    assert {:ok, [_, _]} = PromptVersionPassRate.parse("case_id,version,passed\n1,v1,yes\n1,v2,no\n")
  end

  test "baseline errors" do
    rows = rows!("case_id,version,passed\n1,v1,yes\n1,v2,no\n")
    assert {:error, "unknown baseline \"v9\"; versions in the file: v1, v2"} = PromptVersionPassRate.render(rows, "v9")
    assert {:error, "missing --baseline" <> _} = PromptVersionPassRate.render(rows, nil)
    assert {:error, "unknown baseline \"V1\"" <> _} = PromptVersionPassRate.render(rows, "V1")
  end

  test "mix task prints the report" do
    out = capture_io(fn -> Mix.Tasks.PromptVersionPassRate.run(["sample.csv", "--baseline", "v1"]) end)
    assert out =~ "baseline: v1"
    assert out =~ "v2: +50.0 points"
  end

  test "mix task errors on a missing file, bad baseline and bad option" do
    assert_raise Mix.Error, ~r/cannot read nope.csv/, fn -> Mix.Tasks.PromptVersionPassRate.run(["nope.csv", "--baseline", "v1"]) end
    assert_raise Mix.Error, ~r/missing --baseline/, fn -> Mix.Tasks.PromptVersionPassRate.run(["sample.csv"]) end
    assert_raise Mix.Error, ~r/unknown baseline "v9"/, fn -> Mix.Tasks.PromptVersionPassRate.run(["sample.csv", "--baseline", "v9"]) end
    assert_raise Mix.Error, ~r/bad option/, fn -> Mix.Tasks.PromptVersionPassRate.run(["sample.csv", "--nope", "1"]) end
    assert_raise Mix.Error, ~r/bad option/, fn -> Mix.Tasks.PromptVersionPassRate.run(["sample.csv", "--baseline"]) end
    assert_raise Mix.Error, ~r/usage/, fn -> Mix.Tasks.PromptVersionPassRate.run([]) end
  end
end
