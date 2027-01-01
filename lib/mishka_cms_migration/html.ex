# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Html do
  @moduledoc """
  The one way to read HTML here. An import's HTML comes from another site, so its nesting is limited before the library
  reads it (`MishkaCmsMigration.Html.Nesting`), as browsers do. Of HTML over the limit only the words are kept.
  """

  alias MishkaCmsMigration.Html.Nesting

  @markup ~r/<!--.*?(?:-->|\z)|<(script|style|template|noscript|iframe|object)\b.*?(?:<\/\1\b[^>]*>|\z)|<[^>]*>?/si

  @doc """
  `html`, to query or to walk.

      iex> "<p>Blue</p> mugs" |> MishkaCmsMigration.Html.fragment() |> LazyHTML.to_tree()
      [{"p", [], ["Blue"]}, " mugs"]
  """
  @spec fragment(String.t()) :: LazyHTML.t()
  def fragment(html), do: html |> readable() |> LazyHTML.from_fragment()

  @doc """
  `html` as it is, or its words with no markup when it is nested too deeply to be read.

      iex> MishkaCmsMigration.Html.readable("<p>Blue</p>")
      "<p>Blue</p>"
      iex> MishkaCmsMigration.Html.readable(String.duplicate("<div>", 5_000) <> "Blue<script>x()</script>") |> String.trim()
      "Blue"
  """
  @spec readable(String.t()) :: String.t()
  def readable(html),
    do: if(Nesting.allowed?(html), do: html, else: Regex.replace(@markup, html, " "))
end
