# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Targets.CmsSetting do
  @moduledoc """
  The `"setting"` items of a source, the site's own name and pictures, written to the run's site's
  settings (`MishkaCmsCore.Runtime.Setting`) through the `:set` the Settings page's save runs
  (`MishkaCmsCore.Settings.put_as/4`), as the admin who pressed Import: the admin needs what
  writing the setting takes (`MishkaCmsCore.Settings.write_permission/1`,
  `admin:dashboard:setting` for these), and the core's own rules decide the rest.

  An item is one setting, by its source id:

    * `"title"` — the site's name, its `site.title`, and `"tagline"` — its tagline,
      `site.tagline`;
    * `"logo"` — its logo, `site.logo`, `"icon"` — its icon, `site.favicon`, and `"app_icon"` —
      the same icon as the app icon, `site.app_icon` (WordPress's site icon is 512 px): the item's
      `"value"` is the source id of a file, and the setting is the Media address of the file the
      same run, or an earlier one, wrote for it (`MishkaCmsMigration.Targets.CmsMedia.addresses/2`).
      An import whose file was not written, such as an SVG, skips it as `"file_missing"`; a dry
      run, which writes no file, does not;
    * any other is skipped as `"no_setting"`, in the dry run too.

  ## The site's own

  A setting the site already holds a value of its own for is never written over on the import's
  own say: read before anything is written, in the dry run too (`existing/2`), from the core's
  settings cache, so with no query, it waits for an admin's decision as `"site_has_own"`
  (`MishkaCmsMigration.MigrationItem`'s Decide…). Keep the site's own skips it as
  `"site_own_kept"`; Use the WordPress one writes it over through the same `:set`, and the report
  says so (`note/2`, `"site_own_replaced"`). A value the site takes from the installation's global
  settings, or an empty one, is not the site's own, and is written over by the site's own. Nor is a
  `site.title` that is the site's name as typed: the core gives every new site that title
  (`MishkaCmsCore.Runtime.Resources.Changes.SiteTitleFromName`) and stores the name as its slug
  (`MishkaCmsCore.Runtime.Resources.Changes.InternalName.slug/1`), so a title whose slug is the
  site's name is the core's default, and the source's title is written over it. The site's name is
  read, one query as the system, only when the site holds a title of its own.

  A re-run is held to the rules every target is: a setting the source did not change is
  `"unchanged"`, and one an admin changed or removed in the CMS since is kept as the admin left it
  (`MishkaCmsMigration.Workers.Helpers.Decision`). One the source changed is written again through
  the same `:set`, which writes over the site's row and keeps its id.
  """

  use MishkaCmsMigration.Target,
    kind: "setting",
    resource: MishkaCmsCore.Runtime.Setting,
    create: :set,
    update: :set

  require Ash.Query

  alias MishkaCmsCore.Runtime.Resources.Changes.InternalName
  alias MishkaCmsCore.Runtime.Site
  alias MishkaCmsCore.Settings
  alias MishkaCmsMigration.Source.Item
  alias MishkaCmsMigration.Target
  alias MishkaCmsMigration.Targets.CmsMedia

  @keys %{
    "title" => "site.title",
    "tagline" => "site.tagline",
    "logo" => "site.logo",
    "icon" => "site.favicon",
    "app_icon" => "site.app_icon"
  }
  @files ["logo", "icon", "app_icon"]

  @impl MishkaCmsMigration.Target
  def existing(items, context),
    do:
      for(
        item <- items,
        found = @keys |> Map.get(item.source_id) |> found(item, context),
        into: %{},
        do: {item.source_id, found}
      )

  @impl MishkaCmsMigration.Target
  def note(%Item{source_id: id}, %{record: nil} = context) when is_map_key(@keys, id),
    do: @keys |> Map.fetch!(id) |> own?(context.site_id) |> replaced()

  def note(_item, _context), do: nil

  @impl MishkaCmsMigration.Target
  def prepare(%Item{source_id: id, attrs: %{"value" => file}}, context, write) when id in @files,
    do: [file] |> CmsMedia.addresses(context) |> Map.get(to_string(file)) |> filed(context, write)

  def prepare(%Item{attrs: %{"value" => value}}, context, write),
    do: write.(%{context | prepared: value})

  @impl MishkaCmsMigration.Target
  def attrs(item, context),
    do: %{key: Map.fetch!(@keys, item.source_id), value: %{"value" => context.prepared}}

  defp found(nil, _item, _context), do: {:skipped, "no_setting"}

  defp found(key, item, context),
    do: key |> own?(context.site_id) |> kept(Target.decision(context, item, "site_has_own"))

  defp own?(key, site_id), do: key |> Settings.get_own(nil, site_id) |> own?(key, site_id)

  defp own?(value, _key, _site_id) when value in [nil, ""], do: false

  defp own?(title, "site.title", site_id) when is_binary(title),
    do: InternalName.slug(title) != site_name(site_id)

  defp own?(_value, _key, _site_id), do: true

  defp site_name(site_id) do
    Site
    |> Ash.Query.for_read(:get_any, %{}, authorize?: false)
    |> Ash.Query.filter(id == ^site_id)
    |> Ash.Query.select([:name])
    |> Ash.read_one(authorize?: false)
    |> named()
  end

  defp named({:ok, %Site{name: name}}), do: name
  defp named(_none), do: ""

  defp kept(false, _decision), do: nil
  defp kept(true, "keep"), do: {:skipped, "site_own_kept"}
  defp kept(true, "import"), do: nil
  defp kept(true, nil), do: {:undecided, "site_has_own"}

  defp replaced(true), do: "site_own_replaced"
  defp replaced(false), do: nil

  defp filed(nil, _context, _write), do: {:skipped, "file_missing"}
  defp filed(address, context, write), do: write.(%{context | prepared: address})
end
