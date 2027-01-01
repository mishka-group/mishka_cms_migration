# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Html.NestingTest do
  @moduledoc """
  How deep a page is nested (`MishkaCmsMigration.Html.Nesting`), told from its bytes, beside the tree the library makes of it.
  """
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias MishkaCmsMigration.Html.Nesting

  doctest Nesting

  # A parser opens these by itself, or they hold no element: the walk does not count them.
  @uncounted ~w(html head body tbody tr colgroup area base basefont bgsound br col embed frame hr image img input keygen
                link meta param source track wbr script style title textarea xmp iframe noembed noframes plaintext)

  @names ~w(div p span b i a font nobr ul ol li dl dd dt table tr td th tbody caption colgroup col h1 h2 form button
            object template select option svg path foreignobject math mi annotation-xml style script textarea br hr img
            input frameset noscript ruby rt pre section)

  defp deepest_of(html), do: html |> LazyHTML.from_document() |> LazyHTML.to_tree() |> depth()

  defp depth(nodes) do
    nodes
    |> Enum.map(fn
      {name, _attributes, inside} when name in @uncounted -> depth(inside)
      {_name, _attributes, inside} -> 1 + depth(inside)
      _text -> 0
    end)
    |> Enum.max(fn -> 0 end)
  end

  test "an end tag that may be left out closes what it always did" do
    for {html, deepest} <- [
          {"<p>One<p>Two<p>Three", 1},
          {"<ul><li>One<li>Two<ul><li>Three</ul><li>Four</ul>", 4},
          {"<dl><dt>Mug<dd>Blue<dt>Cup<dd>Red</dl>", 2},
          {"<select><option>A<option>B<option>C</select>", 2},
          {"<table><tr><td>1<td>2<tr><td>3<table><tr><td>4</table></table>", 6},
          {"<p>A<img src=a>B<br>C<input>", 1},
          {"<svg><path d='M0'></path><path d='M1'></path></svg>", 2},
          {"<!-- <div><div> --><script>'<div><div>'</script><p title='<div><div>'>A", 1},
          {"plain words, 1 < 2", 0}
        ] do
      assert {html, Nesting.deepest(html)} == {html, deepest}
      assert deepest_of(html) <= deepest
    end
  end

  test "a long page whose end tags are left out is read" do
    for piece <- [
          "<p>A paragraph",
          "<li>One<li>Two",
          "<tr><td>1<td>2",
          "<p><b>Bold</b> and <i>slanted</i>",
          "<a href=/a>A<a href=/b>B",
          "<div><span>A</span></div>",
          "<svg><g><path d='M0'/></g></svg>",
          "<option>A",
          "<h2>Title<h2>Title",
          "<template><table><tr><td>A</table></template>",
          "<br><img src=a><hr>"
        ] do
      assert Nesting.allowed?(String.duplicate(piece, 5_000)), piece
    end
  end

  test "a page that goes deeper and deeper is not, in whichever way it does" do
    for piece <- [
          "<div>",
          "<ul><li>",
          "<table><tr><td>",
          "<svg>",
          "<math>",
          "<b><p>",
          "<template>",
          "<object>",
          "<a><table>",
          "<x-card>",
          "<svg><foreignobject>",
          "<form><div></form>"
        ] do
      refute Nesting.allowed?(String.duplicate(piece, 20_000)), piece
    end
  end

  test "one tag with no end of attributes is not read, and one with many is" do
    attributes = fn count -> Enum.map_join(1..count, " ", &"data-a#{&1}=1") end

    assert Nesting.allowed?("<p #{attributes.(500)}>A</p>")
    refute Nesting.allowed?("<p #{attributes.(100_000)}>A</p>")
  end

  property "no page is much deeper than it is told" do
    tag =
      gen all(
            name <- member_of(@names),
            kind <- member_of([:open, :open, :close, :empty, :named])
          ) do
        case kind do
          :open -> "<#{name}>"
          :close -> "</#{name}>"
          :empty -> "<#{name}/>"
          :named -> ~s(<#{name} class="a">)
        end
      end

    check all(tags <- list_of(tag, min_length: 1, max_length: 12), max_runs: 300) do
      html = tags |> Enum.join() |> String.duplicate(40)

      case Nesting.deepest(html) do
        :over -> :ok
        told -> assert deepest_of(html) <= 2 * told + 20, html
      end
    end
  end
end
