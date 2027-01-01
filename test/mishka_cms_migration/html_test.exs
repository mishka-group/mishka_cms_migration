# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.HtmlTest do
  @moduledoc "The one way to read HTML (`MishkaCmsMigration.Html`)."
  use ExUnit.Case, async: true

  alias MishkaCmsMigration.Html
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
    assert {:ok, %LazyHTML{}} = Html.fragment("<p>Blue</p>")
  end

  test "HTML that goes deeper and deeper is not read, in whichever way it does, and a long one is" do
    for piece <- ["<div>", "<ul><li>", "<table><tr><td>", "<svg>", "<template>", "<x-card>"] do
      assert {piece, {:error, :depth}} ==
               {piece, piece |> String.duplicate(20_000) |> Html.fragment()}
    end

    for piece <- ["<p>A paragraph", "<li>One<li>Two", "<tr><td>1<td>2", "<br><img src=a><hr>"],
        do: assert({:ok, %LazyHTML{}} = piece |> String.duplicate(5_000) |> Html.fragment())
  end

  test "HTML of more than 5 MB, or a tag with more than 500 attributes, is not read" do
    page = "<p>" <> String.duplicate("a", 4_999_997)
    assert {:ok, %LazyHTML{}} = Html.fragment(page)
    assert Html.fragment(page <> "a") == {:error, :size}

    tag = fn count -> "<p " <> Enum.map_join(1..count, " ", &"data-a#{&1}=1") <> ">Blue</p>" end
    assert {:ok, %LazyHTML{}} = Html.fragment(tag.(500))
    assert Html.fragment(tag.(501)) == {:error, :attributes}
  end

  test "a reusable block that is not read is left out of its post by name, and the rest is kept" do
    raw = ~s|<!-- wp:paragraph --><p>Before</p><!-- /wp:paragraph --><!-- wp:block {"ref":5} /-->|

    for {row, name} <- [
          {%{"title" => %{"raw" => "Offer"}, "content" => %{"raw" => @deep <> "Blue"}}, "Offer"},
          {%{"content" => %{"raw" => @deep}}, "core/block"}
        ] do
      assert [%{html: "<p>Before</p>"}, %{unread: ^name}] =
               Content.call(raw, fn _route, _ids -> %{5 => row} end)
    end
  end
end
