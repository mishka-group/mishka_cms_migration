# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.HtmlTest do
  @moduledoc "The one way to read HTML (`MishkaCmsMigration.Html`), and what an import keeps of HTML that is not read."
  use ExUnit.Case, async: true

  alias MishkaCmsMigration.Html
  alias MishkaCmsMigration.Source.Item
  alias MishkaCmsMigration.Sources.WordPress.Content

  doctest Html

  @deep String.duplicate("<div>", 2_000)

  test "no other module hands a page to the library, but for the editor's own elements" do
    readers =
      for path <- Path.wildcard("lib/**/*.ex"),
          path != "lib/mishka_cms_migration/html.ex",
          line <- path |> File.read!() |> String.split("\n"),
          line =~ ~r/LazyHTML\.(?:from_|parse)/,
          do: Path.basename(path)

    assert readers == ["elementor.ex"]
    assert Html.readable("<p>Blue</p>") == "<p>Blue</p>"
  end

  test "HTML that goes deeper and deeper is not read, in whichever way it does, and a long one is" do
    for piece <- ["<div>", "<ul><li>", "<table><tr><td>", "<svg>", "<template>", "<x-card>"] do
      assert {piece, ""} ==
               {piece, piece |> String.duplicate(20_000) |> Html.readable() |> String.trim()}
    end

    for piece <- ["<p>A paragraph", "<li>One<li>Two", "<tr><td>1<td>2", "<br><img src=a><hr>"] do
      long = String.duplicate(piece, 5_000)
      assert Html.readable(long) == long
    end
  end

  test "HTML of more than 5 MB, or a tag with more than 500 attributes, keeps its words" do
    page = "<p>" <> String.duplicate("a", 4_999_997)
    assert Html.readable(page) == page
    assert Html.readable(page <> "a") == " " <> String.duplicate("a", 4_999_998)

    tag = fn count -> "<p " <> Enum.map_join(1..count, " ", &"data-a#{&1}=1") <> ">Blue</p>" end
    assert Html.readable(tag.(500)) == tag.(500)
    assert Html.readable(tag.(501)) == " Blue "
    assert tag.(501) |> Html.fragment() |> LazyHTML.to_tree() == [" Blue "]
  end

  test "of content nested too deeply only the words are kept, so nothing of it runs on the site" do
    raw = @deep <> ~s|<p onclick="x()">Blue &lt;mugs&gt;</p><script>x()</script><!-- x -->|
    {:ok, item} = Item.build(%{kind: "post", source_id: "1", content: [%{html: raw}]})

    for kept <- [
          Item.html(item),
          raw |> Content.call(fn _route, _ids -> %{} end) |> Enum.map_join(& &1.html)
        ] do
      assert String.replace(kept, ~r/<\/?p>|\s/, "") == "Blue&lt;mugs&gt;"
    end
  end
end
