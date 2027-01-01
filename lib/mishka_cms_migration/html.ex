# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Html do
  @moduledoc """
  The one way to read HTML here. An import's HTML comes from another site, so its size, its nesting and its attributes are
  limited, by the parser's own limits (`LazyHTML.from_fragment/2`). HTML over a limit isn't read: the item it belongs to waits
  for an admin's decision (`MishkaCmsMigration.Workers.Helpers.Decision`, `"unread"`).

      config :mishka_cms_migration, MishkaCmsMigration.Html, most_bytes: 10_000_000

    * `most_bytes` - how large the HTML of one post or page may be, 5 MB unless named;
    * `max_depth` - how deep its elements nest, 512;
    * `max_attributes` - how many attributes one tag has, 500;
    * `memory` - how many bytes its tree takes for each byte of it, 80, and never more than 256 MB;
    * `timeout` - how many milliseconds its reading takes, 1000.
  """

  defmodule Unread do
    @moduledoc "HTML that `MishkaCmsMigration.Html.fragment!/1` did not read, and why (`reason`)."
    defexception [:reason]

    @impl true
    def message(%{reason: reason}), do: "unread: #{reason}"
  end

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

  @typedoc """
  Why HTML isn't read: it is larger than `most_bytes/0`, nests too deeply, has a tag with too many attributes, or is too much
  for the parser.
  """
  @type reason :: :size | :depth | :attributes | :complex

  @doc """
  `html`, to query or to walk, or why it isn't read.

      iex> {:ok, fragment} = MishkaCmsMigration.Html.fragment("<p>Blue</p> mugs")
      iex> LazyHTML.to_tree(fragment)
      [{"p", [], ["Blue"]}, " mugs"]
      iex> "<div>" |> String.duplicate(5_000) |> MishkaCmsMigration.Html.fragment()
      {:error, :depth}
  """
  @spec fragment(String.t()) :: {:ok, LazyHTML.t()} | {:error, reason()}
  def fragment(html) do
    limits = limits()

    cond do
      byte_size(html) > limits[:most_bytes] -> {:error, :size}
      marks(html) > @most_marks -> {:error, :complex}
      true -> parsed(html, limits)
    end
  end

  @doc "`html`, to query or to walk. Raises `MishkaCmsMigration.Html.Unread` when it isn't read."
  @spec fragment!(String.t()) :: LazyHTML.t()
  def fragment!(html) do
    case fragment(html) do
      {:ok, fragment} -> fragment
      {:error, reason} -> raise Unread, reason: reason
    end
  end

  @doc "How many bytes the HTML of one post or page may have."
  @spec most_bytes() :: pos_integer()
  def most_bytes, do: limits()[:most_bytes]

  defp limits,
    do: Keyword.merge(@limits, Application.get_env(:mishka_cms_migration, __MODULE__, []))

  defp marks(html), do: html |> :binary.matches(["<", <<0>>]) |> length()

  # The library raises at a limit: it has no other answer.
  defp parsed(html, limits) do
    memory = min(limits[:memory] * byte_size(html) + @base, @most_memory)
    options = Keyword.take(limits, [:max_depth, :max_attributes, :timeout])
    {:ok, LazyHTML.from_fragment(html, [{:max_memory, memory} | options])}
  rescue
    error in RuntimeError -> {:error, error |> Exception.message() |> limit()}
  end

  defp limit("failed to parse html, elements nest deeper" <> _limit), do: :depth
  defp limit("failed to parse html, a tag has more attributes" <> _limit), do: :attributes
  defp limit(_other), do: :complex
end
