# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Resources.Changes.SourceHost do
  @moduledoc """
  Keeps a run's `source_host` in ACE form (`MishkaCmsCore.Runtime.Idna.site_address/1`), so an admin
  may type `bücher.de` and the run keeps `xn--bcher-kva.de`, the name a re-run, the items it wrote
  and the addresses found in a page's content are compared with. The port stays as typed
  (`xn--bcher-kva.de:8443`).

  A name the conversion refuses (`xn--zz.com`, `ab--cd.com`) is an error on `source_host`, a
  sentence from `MishkaCmsCore.Runtime.Idna.message/1`. A run that names no host is left alone: its
  source answers one from the connection's address (`MishkaCmsMigration.Source.url_host/1`), already
  in ACE form.

  It is the first change of the `create` and `master_create` actions, so the check `auto_wire` appends
  to the resource reads the ACE form.
  """
  use Ash.Resource.Change

  alias MishkaCmsCore.Runtime.Idna

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    case Ash.Changeset.fetch_change(changeset, :source_host) do
      {:ok, host} when is_binary(host) -> blank_or_converted(host, changeset)
      _unchanged_or_none -> changeset
    end
  end

  defp blank_or_converted(host, changeset) do
    case String.trim(host) do
      "" -> changeset
      address -> address |> Idna.site_address() |> put(changeset)
    end
  end

  defp put({:ok, host}, changeset),
    do: Ash.Changeset.force_change_attribute(changeset, :source_host, host)

  defp put({:error, reason}, changeset),
    do: Ash.Changeset.add_error(changeset, field: :source_host, message: Idna.message(reason))
end
