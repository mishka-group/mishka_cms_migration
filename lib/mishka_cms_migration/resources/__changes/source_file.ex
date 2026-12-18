# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Resources.Changes.SourceFile do
  @moduledoc """
  The file a run of a source that reads one (`c:MishkaCmsMigration.Source.file?/0`) is handed,
  kept from the run's creation until it ends (see "The source's file" in
  `MishkaCmsMigration.MigrationRun`).

      create :create do
        argument :file, {:array, :map}
        argument :file_address, :string
        argument :file_content, :string
        change {MishkaCmsMigration.Resources.Changes.SourceFile, step: :take}
        change MishkaCmsMigration.Resources.Changes.CheckConnection
      end

      update :cancel do
        change {MishkaCmsMigration.Resources.Changes.SourceFile, step: :drop}
      end

  `step: :take` drops a `"file"` the connection was typed with, and for a source that reads a file
  takes it in one of three ways, exactly one of them given:

    * `file` — the New import window's upload: the first entry, when it names a file Gervaz staged
      (`MishkaCmsCore.Runtime.Media.staged_upload/2`; any other path, a symbolic link or a folder,
      is not taken). The staged file's path is the connection's `"file"` while the run is checked,
      so `CheckConnection` reads the source's host from it, and a `before_transaction` hook, which
      runs before `CheckConnection`'s connect when it comes first in the action, copies it into
      `files_dir/0` as `<uuid>.xml`.
    * `file_address` — an `http` or `https` address whose path ends in an extension the window's
      upload accepts (`.xml`), downloaded into `files_dir/0`: up to three redirects are followed,
      no request is tried twice, and the download stops once it passes the upload's size limit.
      The address, and each address a redirect sends it on to, is checked as every address a
      source reaches is (see "Safe addresses" in `MishkaCmsMigration.Source`):
      `MishkaCmsCore.Runtime.SafeFetch.download/2` refuses one that is not `https` or points
      inside a private network, asking it nothing, and a file it answers as anything but
      `application/xml`, `text/xml`, `application/rss+xml`, or `application/octet-stream` and
      `text/plain`, which many hosts serve an export as, unless the node allows private addresses
      and no agent asked (a context with `shared.hub`), when it is downloaded as typed. Whether
      the file is a WordPress export is the source's to say, by parsing it, never the header's.
    * `file_content` — the file's bytes, base64-encoded, written into `files_dir/0` once decoded.

  The upload's limits are read from the form (`MishkaGervaz.Resource.Info.form_uploads/1`), so an
  address or a content is held to the same `.xml` and 100 MB as a file dropped in the window, and
  the source then reads it as it reads an upload: a file that is not its export is refused on
  `file` (`CheckConnection`). A refused address or content is an error on its own argument.

  The copy is readable by the CMS's own user alone, and an `after_transaction` hook deletes it when
  the run is not saved. An address or a content is fetched or decoded as the changeset is built,
  so the source can read the host from it; the New import window never sends either, so a form
  only validating what is typed writes nothing.

  `req_options` in the application environment are merged into the download, which is how the
  suite answers it:

      config :mishka_cms_migration, MishkaCmsMigration.Resources.Changes.SourceFile,
        req_options: [plug: {Req.Test, MishkaCmsMigration.Resources.Changes.SourceFile}]

  `step: :drop` deletes the run's file once the action has saved the run, and only a file straight
  inside `files_dir/0`.
  """

  use Ash.Resource.Change
  use Gettext, backend: MishkaCmsCore.Gettext

  alias Ash.Error.Changes.InvalidArgument
  alias MishkaCmsCore.Runtime.{AgentHeex, Idna, Media, SafeFetch}
  alias MishkaCmsMigration.Source

  @handovers [:file, :file_address, :file_content]
  @types [
    "application/xml",
    "text/xml",
    "application/rss+xml",
    "application/octet-stream",
    "text/plain"
  ]
  @max_redirects 3

  @not_kept dgettext_noop("errors", "The file could not be kept on the server: %{reason}.")
  @once dgettext_noop(
          "errors",
          "Hand the file over once: as an upload, an address or its content."
        )
  @address dgettext_noop(
             "errors",
             "Give the address of the %{accept} file, such as https://example.com/export.xml."
           )
  @not_answered dgettext_noop("errors", "The address did not give the file: %{reason}.")
  @not_base64 dgettext_noop("errors", "The file's content is not base64.")
  @too_big dgettext_noop("errors", "The file is larger than %{size} MB.")

  @impl true
  def init(opts) when opts in [[step: :take], [step: :drop]], do: {:ok, opts}
  def init(_opts), do: {:error, "step must be :take or :drop"}

  @impl true
  def change(changeset, [step: :take], _context),
    do: changeset |> Ash.Changeset.get_attribute(:connection) |> untyped(changeset) |> taken()

  def change(changeset, [step: :drop], _context),
    do: Ash.Changeset.after_transaction(changeset, &dropped/2)

  @impl true
  def atomic(changeset, [step: :drop] = opts, context),
    do: {:ok, change(changeset, opts, context)}

  @doc """
  The folder a run's file is kept in until the run ends: `mishka_cms_migration` under the
  installer's project path (`MishkaInstaller.__information__/0`, the volume a host keeps its data
  on, `MISHKA_DATA_DIR` in the CMS), or under the system's temporary folder on a node that names
  none. Neither is a folder the CMS serves.
  """
  @spec files_dir() :: Path.t()
  def files_dir,
    do:
      Path.join(
        MishkaInstaller.__information__().path || System.tmp_dir!(),
        "mishka_cms_migration"
      )

  @doc """
  The New import window's upload of the export file (`MishkaGervaz.Form.Entities.Upload`): its
  accepted extensions and size limit hold an upload, an address and a content alike.
  """
  @spec upload() :: struct()
  def upload,
    do:
      MishkaCmsMigration.MigrationRun
      |> MishkaGervaz.Resource.Info.form_uploads()
      |> Enum.find(&(&1.name == :file))

  defp untyped(%{} = connection, changeset),
    do:
      Ash.Changeset.force_change_attribute(
        changeset,
        :connection,
        Map.drop(connection, ["file", :file])
      )

  defp untyped(_not_a_map, changeset), do: changeset

  defp taken(changeset) do
    changeset
    |> Ash.Changeset.get_attribute(:source)
    |> Source.file?()
    |> handed(changeset)
  end

  defp handed(false, changeset), do: changeset

  defp handed(true, changeset) do
    @handovers
    |> Enum.filter(&given?(Ash.Changeset.get_argument(changeset, &1)))
    |> take(changeset)
  end

  defp given?(value), do: value not in [nil, [], ""]

  defp take([], changeset), do: changeset

  defp take([:file], changeset) do
    with [entry | _] <- Ash.Changeset.get_argument(changeset, :file),
         {:ok, staged} <- entry |> entry_path() |> Media.staged_upload(site_id(changeset)) do
      kept(changeset, staged, new_copy())
    else
      _no_file -> changeset
    end
  end

  defp take([argument], changeset) do
    copy = new_copy()

    changeset
    |> Ash.Changeset.get_argument(argument)
    |> fetched(argument, copy, upload(), changeset.context)
    |> written(changeset, argument, copy)
  end

  defp take(_more, changeset),
    do:
      Ash.Changeset.add_error(changeset, InvalidArgument.exception(field: :file, message: @once))

  defp entry_path(%{path: path}), do: path
  defp entry_path(%{"path" => path}), do: path
  defp entry_path(_entry), do: nil

  defp site_id(changeset),
    do: Ash.Changeset.get_attribute(changeset, :site_id) || changeset.tenant

  defp new_copy, do: Path.join(files_dir(), Ash.UUID.generate() <> ".xml")

  defp fetched(address, :file_address, copy, upload, context) do
    with {:ok, uri} <- address |> ascii_uri() |> addressed(upload),
         :ok <- folder() do
      context |> AgentHeex.agent?() |> Source.checked?() |> download(uri, copy, upload)
    end
  end

  # sobelow_skip ["Traversal.FileModule"]
  # `copy` is a name made in `new_copy/0`, never one a request names.
  defp fetched(content, :file_content, copy, upload, _context) do
    with :ok <- content |> byte_size() |> fits(2 * upload.max_file_size, upload),
         {:ok, bytes} <- content |> Base.decode64(ignore: :whitespace) |> decoded(),
         :ok <- bytes |> byte_size() |> fits(upload.max_file_size, upload),
         :ok <- folder() do
      copy |> File.write(bytes) |> stored()
    end
  end

  defp ascii_uri(address) do
    with {:ok, ascii} <- Idna.url(address), do: URI.new(ascii)
  end

  defp addressed({:ok, %URI{scheme: scheme, host: host, path: path} = uri}, upload)
       when scheme in ["http", "https"] and is_binary(host) and host != "" and is_binary(path) do
    case String.downcase(Path.extname(path)) in upload.accept do
      true -> {:ok, uri}
      false -> {:error, {@address, accept: Enum.join(upload.accept, ", ")}}
    end
  end

  defp addressed(_not_an_address, upload),
    do: {:error, {@address, accept: Enum.join(upload.accept, ", ")}}

  defp decoded({:ok, bytes}), do: {:ok, bytes}
  defp decoded(:error), do: {:error, {@not_base64, []}}

  defp fits(size, limit, _upload) when size <= limit, do: :ok

  defp fits(_size, _limit, upload),
    do: {:error, {@too_big, size: div(upload.max_file_size, 1_000_000)}}

  defp stored(:ok), do: :ok
  defp stored({:error, reason}), do: {:error, {@not_kept, reason: formatted(reason)}}

  defp download(true, uri, copy, upload) do
    uri
    |> URI.to_string()
    |> SafeFetch.download(
      max_bytes: upload.max_file_size,
      content_types: @types,
      max_redirects: @max_redirects,
      req_options: req_options()
    )
    |> moved(copy)
  end

  # sobelow_skip ["Traversal.FileModule"]
  # `copy` is a name made in `new_copy/0`, never one a request names.
  defp download(false, uri, copy, upload) do
    copy
    |> File.open([:write, :binary], &requested(&1, uri, upload.max_file_size))
    |> answered(upload.max_file_size)
  end

  # sobelow_skip ["Traversal.FileModule"]
  # `temp` is the file SafeFetch made and `copy` a name made in `new_copy/0`.
  defp moved({:ok, temp}, copy) do
    placed = with {:error, _elsewhere} <- File.rename(temp, copy), do: File.cp(temp, copy)
    File.rm(temp)
    stored(placed)
  end

  defp moved({:error, sentence}, _copy), do: {:error, {sentence, []}}

  defp requested(file, uri, limit) do
    [
      url: URI.to_string(uri),
      max_redirects: @max_redirects,
      retry: false,
      into: &part(&1, &2, file, limit)
    ]
    |> Req.new()
    |> Req.merge(req_options())
    |> Req.get()
  end

  defp part({:data, _data}, {request, %Req.Response{status: status} = response}, _file, _limit)
       when status != 200,
       do: {:cont, {request, response}}

  defp part({:data, data}, {request, response}, file, limit) do
    size = Req.Response.get_private(response, :size, 0) + byte_size(data)

    response
    |> Req.Response.put_private(:size, size)
    |> part_kept(size <= limit, data, file, request)
  end

  defp part_kept(response, true, data, file, request) do
    IO.binwrite(file, data)
    {:cont, {request, response}}
  end

  defp part_kept(response, false, _data, _file, request), do: {:halt, {request, response}}

  defp answered({:ok, {:ok, %Req.Response{status: 200} = response}}, limit),
    do: response |> Req.Response.get_private(:size, 0) |> within(limit)

  defp answered({:ok, {:ok, %Req.Response{status: status}}}, _limit),
    do: {:error, {@not_answered, reason: "HTTP #{status}"}}

  defp answered({:ok, {:error, exception}}, _limit),
    do: {:error, {@not_answered, reason: Exception.message(exception)}}

  defp answered({:error, reason}, _limit), do: stored({:error, reason})

  defp within(size, limit) when size <= limit, do: :ok
  defp within(_size, limit), do: {:error, {@too_big, size: div(limit, 1_000_000)}}

  # sobelow_skip ["Traversal.FileModule"]
  # `copy` is a name made in `new_copy/0`, never one a request names.
  defp written(:ok, changeset, _argument, copy) do
    File.chmod(copy, 0o600)

    changeset
    |> named(copy)
    |> Ash.Changeset.after_transaction(&kept_if_saved(&1, &2, copy))
  end

  defp written({:error, {message, vars}}, changeset, argument, copy) do
    removed(copy)

    Ash.Changeset.add_error(
      changeset,
      InvalidArgument.exception(field: argument, message: message, vars: vars)
    )
  end

  defp req_options,
    do:
      :mishka_cms_migration
      |> Application.get_env(__MODULE__, [])
      |> Keyword.get(:req_options, [])

  defp kept(changeset, staged, kept) do
    changeset
    |> named(staged)
    |> Ash.Changeset.before_transaction(&keep(&1, staged, kept))
    |> Ash.Changeset.after_transaction(&kept_if_saved(&1, &2, kept))
  end

  defp named(changeset, path),
    do:
      Ash.Changeset.force_change_attribute(
        changeset,
        :connection,
        changeset |> Ash.Changeset.get_attribute(:connection) |> Map.put("file", path)
      )

  # sobelow_skip ["Traversal.FileModule"]
  # `staged` is a file Gervaz staged (`Media.staged_upload/2`) and `kept` a name made in `new_copy/0`.
  defp keep(changeset, staged, kept) do
    with :ok <- folder(),
         :ok <- File.cp(staged, kept),
         :ok <- File.chmod(kept, 0o600) do
      named(changeset, kept)
    else
      {:error, reason} ->
        Ash.Changeset.add_error(
          changeset,
          InvalidArgument.exception(
            field: :file,
            message: @not_kept,
            vars: [reason: formatted(reason)]
          )
        )
    end
  end

  # sobelow_skip ["Traversal.FileModule"]
  # `files_dir/0` is the extension's own folder, never one a request names.
  defp folder do
    with :ok <- File.mkdir_p(files_dir()), do: File.chmod(files_dir(), 0o700)
  end

  defp formatted(reason), do: reason |> :file.format_error() |> List.to_string()

  defp kept_if_saved(_changeset, {:ok, _run} = saved, _kept), do: saved

  defp kept_if_saved(_changeset, refused, kept) do
    removed(kept)
    refused
  end

  defp dropped(_changeset, {:ok, %{connection: %{"file" => path}}} = saved)
       when is_binary(path) do
    removed(path)
    saved
  end

  defp dropped(_changeset, result), do: result

  defp removed(path), do: path |> Path.expand() |> Path.dirname() |> own?() |> removed(path)

  defp own?(dir), do: dir == Path.expand(files_dir())

  # sobelow_skip ["Traversal.FileModule"]
  # Only a file straight inside `files_dir/0` is removed.
  defp removed(true, path), do: File.rm(path)
  defp removed(false, _path), do: :ok
end
