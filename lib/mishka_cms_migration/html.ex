# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Html do
  @moduledoc """
  The one way to read HTML here. An import's HTML comes from another site, so its size, its nesting and its attributes are
  limited, by the parser's own limits (`LazyHTML.from_fragment/2`). Of HTML over a limit only the words are kept.

      config :mishka_cms_migration, MishkaCmsMigration.Html, most_bytes: 10_000_000

    * `most_bytes` - how large the HTML of one post or page may be, 5 MB unless named;
    * `max_depth` - how deep its elements nest, 512;
    * `max_attributes` - how many attributes one tag has, 500;
    * `memory` - how many bytes its tree takes for each byte of it, 80, and never more than 256 MB;
    * `timeout` - how many milliseconds its reading takes, 1000.
  """

  @limits [
    most_bytes: 5_000_000,
    max_depth: 512,
    max_attributes: 500,
    memory: 80,
    timeout: 1_000
  ]
  # What a tree takes however small its HTML is.
  @base 16_000_000
  @most_memory 256_000_000
  @most_marks 500_000

  # Only for HTML the parser does not read.
  @markup ~r/<!--.*?(?:-->|\z)|<(script|style|template|noscript|iframe|object)\b.*?(?:<\/\1\b[^>]*>|\z)|<[^>]*>?|\x00+/si

  @doc """
  `html`, to query or to walk.

      iex> "<p>Blue</p> mugs" |> MishkaCmsMigration.Html.fragment() |> LazyHTML.to_tree()
      [{"p", [], ["Blue"]}, " mugs"]
  """
  @spec fragment(String.t()) :: LazyHTML.t()
  def fragment(html) do
    case read(html) do
      {:ok, fragment} -> fragment
      :error -> html |> words() |> LazyHTML.from_fragment()
    end
  end

  @doc """
  `html` as it is, or its words with no markup when it is over a limit.

      iex> MishkaCmsMigration.Html.readable("<p>Blue</p>")
      "<p>Blue</p>"
      iex> MishkaCmsMigration.Html.readable(String.duplicate("<div>", 5_000) <> "Blue<script>x()</script>") |> String.trim()
      "Blue"
  """
  @spec readable(String.t()) :: String.t()
  def readable(html) do
    case read(html) do
      {:ok, _fragment} -> html
      :error -> words(html)
    end
  end

  defp words(html), do: Regex.replace(@markup, html, " ")

  defp read(html) do
    limits = Keyword.merge(@limits, Application.get_env(:mishka_cms_migration, __MODULE__, []))

    case byte_size(html) <= limits[:most_bytes] and marks(html) <= @most_marks do
      true -> parsed(html, limits)
      false -> :error
    end
  end

  defp marks(html), do: html |> :binary.matches(["<", <<0>>]) |> length()

  # The library raises at a limit: it has no other answer.
  defp parsed(html, limits) do
    memory = min(limits[:memory] * byte_size(html) + @base, @most_memory)
    options = Keyword.take(limits, [:max_depth, :max_attributes, :timeout])
    {:ok, LazyHTML.from_fragment(html, [{:max_memory, memory} | options])}
  rescue
    RuntimeError -> :error
  end
end
