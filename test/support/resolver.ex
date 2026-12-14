# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Test.Resolver do
  @moduledoc """
  The suite's name resolver for `MishkaCmsCore.Runtime.SafeFetch` (its `:resolver`, set in
  `config/test.exs`), so a checked address never asks the network. A few names stand for the ways a
  name can lead inside a private network; every other name answers one public address,
  `public/0`, which a test sees a request pinned to.

    * `localhost` — the loopback addresses, IPv4 and IPv6;
    * `inside.test` — a private address (`10.0.0.7`);
    * `metadata.test` — the cloud metadata address (`169.254.169.254`);
    * `both.test` — a public address and a private one;
    * `nowhere.test` — no address at all.
  """

  @public {93, 184, 215, 14}

  @named %{
    "localhost" => {:ok, [{127, 0, 0, 1}, {0, 0, 0, 0, 0, 0, 0, 1}]},
    "inside.test" => {:ok, [{10, 0, 0, 7}]},
    "metadata.test" => {:ok, [{169, 254, 169, 254}]},
    "both.test" => {:ok, [@public, {192, 168, 1, 20}]},
    "nowhere.test" => {:error, :nxdomain}
  }

  @doc "The addresses `host` resolves to."
  @spec addresses(String.t()) :: {:ok, [:inet.ip_address()]} | {:error, atom()}
  def addresses(host), do: Map.get(@named, String.downcase(host), {:ok, [@public]})

  @doc "The address every name outside the list resolves to, as a string."
  @spec public() :: String.t()
  def public, do: @public |> :inet.ntoa() |> to_string()
end
