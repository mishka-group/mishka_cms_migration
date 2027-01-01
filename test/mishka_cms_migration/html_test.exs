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
