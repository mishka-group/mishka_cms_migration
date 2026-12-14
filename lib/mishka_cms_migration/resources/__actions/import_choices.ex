# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Resources.Actions.ImportChoices do
  @moduledoc """
  What a new run can be given, as the New import window offers it: the Migration page's source
  cards, and what an agent reads through `migration:migration_run:import_choices` before it
  creates a run the way an admin does in the window.

  ## Usage

      action :import_choices, :map do
        validate {MishkaCmsCore.Runtime.Resources.Validations.TenantContext, require_master: false}
        run MishkaCmsMigration.Resources.Actions.ImportChoices
      end

      MishkaCmsMigration.import_choices!(actor: admin, tenant: site.id)
      #=> %{
      #     sources: [
      #       %{id: "wordpress", label: "WordPress", file: nil,
      #         connection: [%{name: "url", label: "Address", required: true, secret: false}, ...]},
      #       %{id: "wordpress_file", label: "WordPress export file", connection: [],
      #         file: %{accept: [".xml"], max_size: 100_000_000}}
      #     ],
      #     bring: [%{name: "bring_posts", label: "Posts", type: "toggle", default: true}, ...],
      #     choices: [
      #       %{name: "authors", label: "Authors", type: "select", default: "connect",
      #         options: [%{label: "Match by email, skip the rest", value: "connect"}, ...]},
      #       ...
      #     ],
      #     languages: [%{code: "en", name: "English"}, ...]
      #   }

  Each part is what the window draws, read from the same functions:

    * `sources` — every installed source (`MishkaCmsMigration.Source.all/0`): the connection keys
      its Where from asks for (`c:MishkaCmsMigration.Source.form_fields/0`; `secret` is the one
      kept sealed), or, for a source that reads a file, the upload's accepted extensions and size
      limit (`MishkaCmsMigration.Resources.Changes.SourceFile.upload/0`), which the run's
      `file_address` or `file_content` is held to.
    * `bring` — What to bring's switches (`MishkaCmsMigration.MigrationRun.bring_choices/1`), the
      `bring` argument's keys.
    * `choices` — Choices for this run (`MishkaCmsMigration.MigrationRun.run_choices/1`), the
      `options` keys, with the site's own pages among the posts list page's options.
    * `languages` — the site's languages (`MishkaCmsMigration.MigrationRun.language_choices/1`),
      the `language` argument's codes.

  Each choice carries the default a run takes when it is left out
  (`MishkaCmsMigration.MigrationRun.Options`). The site is the tenant, or on the master twin the
  `site_id` a master names; with none, `languages` are the installation's own and the posts list
  page offers no page.
  Labels are in the reader's language.
  """
  use Ash.Resource.Actions.Implementation

  alias MishkaCmsMigration.{MigrationRun, Source}
  alias MishkaCmsMigration.MigrationRun.Options
  alias MishkaCmsMigration.Resources.Changes.SourceFile

  @impl true
  def run(input, _opts, _context) do
    site_id = Ash.ActionInput.get_argument(input, :site_id) || input.tenant
    state = %{form: %{params: %{"site_id" => site_id}}}
    {:ok, defaults} = Options.builder(%{})
    upload = SourceFile.upload()

    {:ok,
     %{
       sources: Enum.map(Source.all(), &source(&1, upload)),
       bring: state |> MigrationRun.bring_choices() |> Enum.map(&choice(&1, defaults)),
       choices: state |> MigrationRun.run_choices() |> Enum.map(&choice(&1, defaults)),
       languages:
         for({name, code} <- MigrationRun.language_choices(state), do: %{code: code, name: name})
     }}
  end

  defp source(source, upload) do
    %{
      id: source.id(),
      label: Source.label(source.id()),
      connection: Enum.map(source.form_fields(), &key/1),
      file: file(source.file?(), upload)
    }
  end

  defp key(key) do
    %{
      name: to_string(key[:name]),
      label: label(key[:label]),
      required: key[:required] == true,
      secret: key[:type] == :password
    }
  end

  defp file(true, upload), do: %{accept: upload.accept, max_size: upload.max_file_size}
  defp file(false, _upload), do: nil

  defp choice(choice, defaults), do: choice |> Map.new() |> shaped(defaults)

  defp shaped(choice, defaults) do
    %{
      name: to_string(choice.name),
      label: label(choice.label),
      type: to_string(choice.type),
      default: Map.get(defaults, choice.name)
    }
    |> offered(choice)
  end

  defp offered(shaped, %{type: :select, options: options}),
    do:
      Map.put(
        shaped,
        :options,
        for({text, value} <- options, do: %{label: label(text), value: value})
      )

  defp offered(shaped, _choice), do: shaped

  defp label(text), do: Gettext.dgettext(MishkaCmsCore.Gettext, "mishka_gervaz", text)
end
