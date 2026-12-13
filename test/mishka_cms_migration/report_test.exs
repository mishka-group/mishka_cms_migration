# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.ReportTest do
  @moduledoc """
  The report a run keeps: every item counted, by kind in the order met, and only the last entries
  kept, so it stays small however large the site; and an entry's reason as the admin reads it.
  """
  use ExUnit.Case, async: true

  import MishkaCmsCore.Test.Text, only: [unmarked: 1]

  alias MishkaCmsMigration.{MigrationItem, MigrationRun, Report}

  defp add_many(report, kind, ids, outcome),
    do: Enum.reduce(ids, report, &Report.add(&2, Report.entry(kind, "#{&1}", nil, outcome, nil)))

  test "counts every item and keeps only the last entries, in the order they were met" do
    total = Report.max_entries() * 2 + 500

    report = Report.new() |> add_many("post", 1..total, :created) |> Report.done()

    assert report.counts == %{created: total, updated: 0, skipped: 0, failed: 0, undecided: 0}
    assert length(report.entries) == Report.max_entries()
    assert hd(report.entries).source_id == "#{total - Report.max_entries() + 1}"
    assert List.last(report.entries).source_id == "#{total}"
    assert Map.keys(report) |> Enum.sort() == [:counts, :duplicates, :entries, :guests, :kinds]
  end

  test "lists each kind that had an item, in the order the kinds were met" do
    report =
      Report.new()
      |> add_many("user", 1..2, :created)
      |> add_many("post", 1..1, :skipped)
      |> add_many("user", 3..3, :failed)
      |> Report.done()

    assert [%{kind: "user", created: 2, failed: 1}, %{kind: "post", skipped: 1}] = report.kinds
  end

  test "a job of picked items puts its entries in the run's report, each counted once" do
    report =
      Report.new()
      |> add_many("tag", 1..2, :created)
      |> Report.add(Report.entry("menu", "23", "Footer", :undecided, "menu_goes_to"))
      |> Report.done()

    picked =
      Report.new()
      |> Report.add(Report.entry("menu", "23", "Footer", :created, nil))
      |> Report.add(Report.entry("post", "9", "New", :skipped, "waits_for: category"))
      |> Report.done()

    merged = Report.merge(report, picked)

    assert merged.counts == %{created: 3, updated: 0, skipped: 1, failed: 0, undecided: 0}

    assert [
             %{kind: "tag", created: 2},
             %{kind: "menu", created: 1, undecided: 0},
             %{kind: "post"}
           ] =
             merged.kinds

    assert Enum.map(merged.entries, &{&1.source_id, &1.outcome}) ==
             [{"1", :created}, {"2", :created}, {"23", :created}, {"9", :skipped}]

    assert Report.merge(nil, picked) == picked
  end

  test "an entry's reason reads in words, each of its parts, and a reason of the CMS as it is" do
    assert unmarked(
             MigrationRun.reason_label("draft_from_pending; unconverted: acme/callout, gallery")
           ) ==
             "Pending review at the source, so a draft; kept as text: acme/callout, gallery"

    assert unmarked(MigrationRun.reason_label("draft_from_password")) ==
             "Password-protected at the source, so a draft"

    assert unmarked(MigrationRun.reason_label("title: is required; slug: is required")) ==
             "title: is required; slug: is required"

    label =
      unmarked(
        MigrationRun.reason_label(
          "frames_allowed: https://www.youtube.com, https://player.vimeo.com"
        )
      )

    assert label =~ "https://www.youtube.com, https://player.vimeo.com"
    refute label =~ "frames_allowed"

    for code <- ~w(player_not_allowed waits_for_admin player_left_out),
        do: refute(unmarked(MigrationRun.reason_label(code)) == code)
  end

  test "every conflict an admin may answer is named in words, as a Decisions card says it" do
    for code <- MigrationItem.conflict_codes(),
        do: assert(unmarked(MigrationRun.reason_label(code)) != code, "#{code} has no words")
  end

  test "a comment left out, or written as a guest's, says why in words" do
    for code <- ~w(page_comment not_a_comment spam_or_trash guest_email_dropped),
        do: refute(unmarked(MigrationRun.reason_label(code)) == code)

    assert unmarked(MigrationRun.reason_label("guest_comment: Sara")) =~ "Sara"
    assert MigrationRun.kind_label("comment") == "Comments"
  end
end
