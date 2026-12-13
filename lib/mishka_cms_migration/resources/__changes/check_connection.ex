# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Resources.Changes.CheckConnection do
  @moduledoc """
  Connects to a new run's source before the run is saved
  (`MishkaCmsMigration.Source.connect/4`, with the run's `connection` and its sealed secret
  opened), so a run is only kept for a source it can reach; a refusal is also told on telemetry.
  What the source says of itself
  (`c:MishkaCmsMigration.Source.extra/1`) becomes the run's `extra`.

  A run that names no `source_host` takes the host its source reads from the connection
  (`c:MishkaCmsMigration.Source.host/1`), so an admin types the address once. The action lists
  `source_host` in `allow_nil_input`, so a connection with no host is refused once, on the
  connection, rather than again as a missing host.

  A refusal is an error on the run's `connection`, in words for the reasons
  `MishkaCmsMigration.Source` names, an address the source may not reach in the words of
  `MishkaCmsMigration.Source.reach/2`, and as the reason itself for any other; a connection the
  source reads no host from is refused as `:invalid_address`. For a source that reads a file
  (`c:MishkaCmsMigration.Source.file?/0`) it is an error on the run's `file`, the form's upload,
  instead: `:no_file` when the run was handed none and `:unreadable_file` when the source reads no
  host from it, both put in words as well. A file `MishkaCmsMigration.Resources.Changes.SourceFile`
  already refused, such as an address that did not answer, keeps its own error alone. A run of a source that is not installed is left to
  `MishkaCmsMigration.Resources.Validations.SourceInstalled`.

      create :create do
        allow_nil_input [:source_host]
        change MishkaCmsMigration.Resources.Changes.CheckConnection
        validate present(:source_host), only_when_valid?: true
        change &MishkaCmsMigration.MigrationRun.seal_secret/2
      end

  A run created with a context that carries `shared.hub`, an agent's through the CMS hub, is
  connected as an agent's (`agent?: true`, see "Safe addresses" in `MishkaCmsMigration.Source`),
  so the address it names is checked on any node.

  The source is handed the connection as the run keeps it, as JSON with string keys, which is how
  a job reads it back; guarded_struct has turned the keys it knows into atoms by then.

  It connects in a `before_transaction` hook: once, when the action runs, outside its
  transaction, and never while a form only validates what is typed. The hook opens the secret
  `seal_secret/2` sealed, so it needs that change in the same action, and for a source that reads
  a file it needs `MishkaCmsMigration.Resources.Changes.SourceFile` before it, which keeps the file
  in its own hook first.
  """

  use Ash.Resource.Change
  use Gettext, backend: MishkaCmsCore.Gettext

  alias Ash.Error.Changes.{InvalidArgument, InvalidAttribute}
  alias MishkaCmsCore.Runtime.AgentHeex
  alias MishkaCmsMigration.MigrationRun
  alias MishkaCmsMigration.Source

  @messages %{
    invalid_address:
      dgettext_noop("errors", "Type the site's address, such as https://example.com."),
    unreachable: dgettext_noop("errors", "Nothing answered at this address."),
    no_site: dgettext_noop("errors", "No %{source} site answers at this address."),
    unauthorized:
      dgettext_noop(
        "errors",
        "%{source} did not accept this user and application password. If both are right, ask your host to let the Authorization header through."
      ),
    no_file: dgettext_noop("errors", "Choose the %{source} to read."),
    unreadable_file:
      dgettext_noop(
        "errors",
        "This is not a %{source}, or it is damaged. Make the export again and choose its .xml file."
      )
  }

  @other dgettext_noop("errors", "Could not connect to %{source}: %{reason}.")

  @handovers [:file, :file_address, :file_content]

  @impl true
  def change(changeset, _opts, _context) do
    changeset
    |> Ash.Changeset.get_attribute(:source)
    |> Source.fetch()
    |> check(changeset)
  end

  defp check({:error, :not_installed}, changeset), do: changeset

  defp check({:ok, source}, changeset) do
    changeset
    |> Ash.Changeset.get_attribute(:source_host)
    |> hosted(source, changeset)
    |> Ash.Changeset.before_transaction(&connect(source, &1))
  end

  defp hosted(host, _source, changeset) when is_binary(host) and host != "", do: changeset

  defp hosted(_none, source, changeset),
    do: changeset |> connection() |> source.host() |> host_from(source, changeset)

  defp host_from(host, _source, changeset) when is_binary(host) and host != "",
    do: Ash.Changeset.force_change_attribute(changeset, :source_host, host)

  defp host_from(_none, source, changeset),
    do: changeset.errors |> Enum.any?(&handover_refused?/1) |> unhosted(source, changeset)

  defp handover_refused?(%{field: field}), do: field in @handovers
  defp handover_refused?(_error), do: false

  defp unhosted(true, _source, changeset), do: changeset

  defp unhosted(false, source, changeset),
    do: Ash.Changeset.add_error(changeset, refused(source, unread(source.file?(), changeset)))

  defp unread(false, _changeset), do: :invalid_address
  defp unread(true, changeset), do: changeset |> connection() |> unread_file()

  defp unread_file(%{"file" => _file}), do: :unreadable_file
  defp unread_file(_no_file), do: :no_file

  defp connect(source, changeset) do
    connection = connection(changeset)
    sealed = Ash.Changeset.get_attribute(changeset, :connection_secret)

    with {:ok, secret} <- MigrationRun.open_secret(%{connection_secret: sealed}),
         {:ok, conn} <-
           Source.connect(source, connection, secret, %{
             site_id: changeset.tenant,
             source_host: Ash.Changeset.get_attribute(changeset, :source_host),
             agent?: AgentHeex.agent?(changeset.context)
           }) do
      Ash.Changeset.force_change_attribute(changeset, :extra, source.extra(conn))
    else
      {:error, reason} -> Ash.Changeset.add_error(changeset, refused(source, reason))
    end
  end

  defp connection(changeset),
    do:
      (Ash.Changeset.get_attribute(changeset, :connection) || %{})
      |> Jason.encode!()
      |> Jason.decode!()

  defp refused(source, reason) do
    {error, field} = refused_on(source.file?())

    error.exception(
      field: field,
      message: worded(reason),
      vars: [source: source.label(), reason: MishkaCmsMigration.Report.reason(reason)]
    )
  end

  @doc """
  What a refusal of `source` for `reason` says to the admin, translated: the words of a reason
  `MishkaCmsMigration.Source` names, such as "Nothing answered at this address.", else
  "Could not connect to …" with the reason. The New import window's Next says it as the save does
  (`MishkaCmsMigrationWeb.Live.Admin.Dashboard.ImportSteps`).
  """
  @spec message(module(), term()) :: String.t()
  def message(source, reason),
    do:
      Gettext.dgettext(MishkaCmsCore.Gettext, "errors", worded(reason),
        source: source.label(),
        reason: MishkaCmsMigration.Report.reason(reason)
      )

  defp worded({:unsafe_address, sentence}), do: sentence
  defp worded(reason), do: Map.get(@messages, reason, @other)

  defp refused_on(false), do: {InvalidAttribute, :connection}
  defp refused_on(true), do: {InvalidArgument, :file}
end
