# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Targets.CmsPage do
  @moduledoc """
  The `"page"` items of a source written as the CMS's own pages (`MishkaCmsCore.Runtime.Page`),
  through the `:create` and `:update` an admin's own page form runs, on the run's site and as the
  admin who pressed Import: the admin needs the core's `admin:dashboard:runtime:page`, and the
  core's own rules decide the rest, such as that a path is unique within a site and that a page's
  template must compile.

  An item's title is the page's title, its content pieces, converted, the page's template (below),
  and the page is in the language the item names (a site that runs Polylang or WPML names one),
  joined as one group with the pages that are its other editions, whatever order they are imported
  in, or, for an item that names none, in the language the site leads with
  (`MishkaCmsMigration.Targets.Helpers.Editions`). An item in a language the site does not publish
  in waits for an admin's decision, and so does one whose language a source that runs a language
  plugin does not say, in the dry run too. It is
  drawn in the site's `site-main` layout (`MishkaCmsCore.Runtime.SiteLayout.layout_id/1`), between
  the header and the footer every page of the site shares, as the pages an extension provisions are.
  The core names the page after its title, as it does for a page typed in the form.

  ## Its path

  The page's path is the path of its address at the source, without the host and the trailing `/`:
  `http://old.example/about/team/` is `/about/team`, so a page under its parent keeps the nested
  path and needs nothing from the parent's record. A page that has no address of its own yet, such
  as a draft whose `"link"` is `/?page_id=30`, takes the one WordPress would give it, from the
  `"permalink_template"` it answers (`MishkaCmsMigration.Sources.WordPress` keeps it in `extra`)
  with the page's slug in it. A segment WordPress keeps percent-encoded, a slug written in another
  script, is decoded, as the core stores and matches a path
  (`MishkaCmsCore.Runtime.Redirects.normalize_path/1`): `/fa/%D9%88...` is `/fa/وردپرس`, so the
  page answers the address it had and its old address needs no redirect.

  The source's front page is the page whose address is `/`. Its posts page, where WordPress draws
  the list of posts and not the page, is skipped as `"posts_list_here"` while the run serves the
  Blog's list there (the run's `blog_pages` `"use"`, `posts_page` `"source"` and the source's `front_page` naming the page
  and its address, `MishkaCmsMigration.Targets.Helpers.BlogPages`); otherwise it is a page as any other. A page whose address the
  site already answers waits for an admin's decision (`"slug_taken"`,
  `MishkaCmsMigration.MigrationItem`'s Decide…), also when the site's page is not live: the site
  has a page at the same path, such as its home at `/`, or one whose path captures the language
  answers the same public address, such as the site's `/:lang/about` for `/about` or the Blog's
  `/:lang/blog` for `/blog`. Addresses are compared as the core's own check compares them
  (`MishkaCmsCore.Runtime.PageEditions.urls/3` with the primary language unprefixed), so the page
  the core would refuse to put live beside the site's is asked about first, never failed. The
  site's pages that could answer are read in one query: those at the items' paths and addresses,
  and those whose path captures the language. Nothing is ever written over a page an admin made.
  Connect to the existing record makes the item that page, kept as it is, and the pages under it
  are written as the walk writes any child. Import as new with another slug writes the item as a
  page of its own, its path's last part followed by its source id, `/contact-29` for `/contact` and
  `/home-2` for a front page whose slug is `home`, and the report says so (`"another_slug"`). A
  page under one that waits is skipped, as the walk does for any item whose parent was not
  imported, naming that page (`"parent_undecided: <parent>"`).

  ## Status

  By the run's `pages` choice (`MishkaCmsMigration.MigrationRun`'s options):

    * `"publish"` — a page WordPress has published is live at its path (`active`); a draft, and any
      other, is a page that is not live;
    * `"draft"` (the default) — every page is a page that is not live, at the path it would have,
      so nothing goes live until an admin publishes it.

  The core has no page pending review, private, behind a password or scheduled, so `"pending"`,
  `"private"`, a page with a `"password"` (in its `extra`) and `"future"` are never live, and the
  report says so for each (`note/2`: `"draft_from_pending"`, `"draft_from_private"`,
  `"draft_from_password"`, `"draft_from_future"`), in the dry run too.

  ## Its template

  A page is compiled as HEEx, in which `{...}` and `<%= ... %>` are Elixir the page runs, so the
  content, which is only text and markup, is written so that it cannot be either:

    * it is read and written back with an HTML parser (`LazyHTML`), so its tags are balanced and
      the `<` of every text and attribute value is `&lt;`;
    * the `<%` that is left, in a script, a style or a comment, whose text is not escaped, is
      written `&lt;%`, so no EEx tag opens;
    * all of it sits inside one `<div phx-no-curly-interpolation>`, which makes HEEx read every `{`
      under it as text, however deep. A `{` in a paragraph, in a code block, or in the raw text of
      a block nobody converted is shown as it was.

  The builder opens the page with that `div` as its root. An element WordPress had, with an
  attribute name HEEx reads as code (`:if`, or one in braces), is refused by the core's compile
  check with its own sentence, and the item fails with it. A deployment that turned hand-written
  templates off (`config :mishka_cms_core, :page_code, :off`) refuses every page the same way.

  ## Its pictures and files

  Its `"media"` name the addresses of its content that are files of the source, and each `src`,
  `href`, video `poster` and `srcset` candidate of them points at the Media address of the file the
  same run, or an earlier one, wrote for it (`MishkaCmsMigration.Targets.CmsMedia.relinked/3`), a
  size WordPress made of a file too. The address of a file that was not written is kept as it is,
  and so is every other link; an `srcset` candidate of such a file is named in the report
  (`"srcset_file_missing"`).

  ## Its links to pages

  Its `"pages"` name the links of its content that point at a page of the source, each by its
  `href` as written and the address WordPress gives that page (the WordPress source finds them,
  `MishkaCmsMigration.Sources.WordPress`). Each such link points at the path that page is written
  at instead (`relinked/3`), however the link was written, and keeps its `?query` and `#fragment`:
  `http://old.example/about/team/#staff` becomes `/about/team#staff`, and a link to a page an
  admin decided to import as new beside the site's own (`"slug_taken"`) its other path,
  `/contact-29`. It is the path the run writes the page at, so a page that links to one listed
  after it points at it too. A page with no
  address of its own yet, such as a draft, and any other link, such as a category's or a feed's,
  is kept as it is. The same links in a post point at the same paths
  (`MishkaCmsMigration.Targets.BlogPost`).

  ## Its SEO

  Its `"seo"`, what Yoast SEO or Rank Math kept for it (the WordPress source reads it), is the
  page's `seo_tags` (`MishkaCmsMigration.Targets.Helpers.SeoTags`): its title, description, robots,
  share image, as the Media file it was imported as, and a canonical address on another site. A tag
  the core's head refuses, such as a `javascript:` canonical, is left out and the page is still
  written; the report names it (`"head_tags_left_out: <markup>"`).

  ## Its videos

  A YouTube or Vimeo player its content frames (the WordPress source makes one of each embed) is
  allowed on the site before the page is written, in an import only, as the admin
  (`MishkaCmsMigration.Targets.Helpers.Frames`), and the report names them
  (`"frames_allowed: <origins>"`), in the dry run too. For an admin who may not change the site's
  settings the page waits for an admin's decision (`"player_not_allowed"`), once its path does not,
  in the dry run too (`waiting/2`), also a page an earlier import wrote: Wait for an admin keeps it
  for a run by one who may, and Import without the player writes it with that player left out
  (`"player_left_out"`).

  ## Its scripts

  A page whose content holds a `<script>` or an inline event handler (`onclick`, `onerror`, ...)
  waits for an admin's decision (`"scripts: <found>"`,
  `MishkaCmsMigration.Targets.Helpers.Scripts`), in the dry run too: Remove them writes it without
  them (`"scripts_removed: <found>"`), and Keep them (I trust this content) writes it as it is
  (`"scripts_kept: <found>"`).

  ## Its Elementor layout

  A page laid out with Elementor arrives as the page builder's own elements
  (`MishkaCmsMigration.Sources.WordPress.Elementor`), and is written as any other page. One with
  widgets the CMS has no equivalent for, such as a form, a slider or a map, waits for an admin's
  decision (`"unsupported_widgets: <names>"`, `MishkaCmsMigration.Targets.Helpers.Widgets`), once
  its path does not, in the dry run too (`waiting/2`), also a page an earlier import wrote: Import
  with the fallback HTML for those parts writes it with what Elementor drew for them
  (`"fallback_html: <names>"`, and `"no_fallback: <names>"` for those it drew nothing for), and
  Leave the page out leaves it out.
  """

  use MishkaCmsMigration.Target,
    kind: "page",
    resource: MishkaCmsCore.Runtime.Page,
    create: :create,
    update: :update

  require Ash.Query

  alias MishkaCmsCore.Runtime.{Languages, Page, PageEditions, Redirects, SiteLayout}
  alias MishkaCmsMigration.Html
  alias MishkaCmsMigration.Source.Item
  alias MishkaCmsMigration.Target
  alias MishkaCmsMigration.Targets.CmsMedia

  alias MishkaCmsMigration.Targets.Helpers.{
    BySlug,
    ContentChecks,
    Editions,
    Frames,
    Read,
    Scripts,
    SeoTags,
    Status,
    Widgets
  }

  @drafted ["pending", "private", "password", "future"]
  @compared "prefix_others"

  @impl MishkaCmsMigration.Target
  def attrs(item, context) do
    item
    |> Editions.attrs(context, Page)
    |> Map.merge(%{
      title: item.title,
      path:
        item
        |> path()
        |> placed(item.source_id, slug(item), Target.decision(context, item, "slug_taken")),
      template: template(item, context),
      active: active?(item, context),
      seo_tags: SeoTags.call(item, context, nil),
      layout_id: SiteLayout.layout_id(context.site_id)
    })
  end

  @impl MishkaCmsMigration.Target
  def existing(items, context) do
    {listed, items} = Enum.split_with(items, &posts_page?(&1, context))

    addressed =
      for item <- items, path = path(item), do: {item, path, addresses(item, path, context)}

    pages =
      addressed |> Enum.flat_map(&stored_paths(&1, context)) |> Enum.uniq() |> taken(context)

    for(
      {item, path, addresses} <- addressed,
      page = answering(pages, path, addresses, context.site_id),
      found = held(page, Target.decision(context, item, "slug_taken")),
      into: %{},
      do: {item.source_id, found}
    )
    |> Map.merge(Map.new(listed, &{&1.source_id, {:skipped, "posts_list_here"}}))
  end

  # THE SOURCE'S POSTS PAGE, where the run serves the Blog's list of posts instead
  # (`MishkaCmsMigration.Targets.Helpers.BlogPages`): WordPress draws the list there, not the page.
  defp posts_page?(%Item{source_id: id}, %{
         options: %{posts_page: "source", blog_pages: "use"},
         front_page: %{"page_for_posts" => id, "posts_page_link" => link}
       })
       when is_binary(link),
       do: true

  defp posts_page?(_item, _context), do: false

  @impl MishkaCmsMigration.Target
  def prepare(item, context, write),
    do:
      with(
        :ok <- ContentChecks.call(item, context),
        do: Editions.lead(item, context, __MODULE__, write)
      )

  @impl MishkaCmsMigration.Target
  def waiting(item, context), do: ContentChecks.waiting(item, context)

  @impl MishkaCmsMigration.Target
  def note(item, context),
    do:
      [
        Editions.note(item, context),
        item |> Status.call() |> drafted(),
        BySlug.note(item, context),
        Widgets.note(item, context),
        Scripts.note(item, context),
        CmsMedia.srcset_note(item, context),
        Frames.note(item, context),
        SeoTags.note(item, context)
      ]
      |> Enum.reject(&is_nil/1)
      |> noted()

  @doc """
  `html` with each link that `pages` names, an `href` as the source wrote it to the `"link"` and
  `"id"` of the page it is (`MishkaCmsMigration.Sources.WordPress`'s `pages`), pointing at the path
  the CMS serves that page at, with the link's own `?query` and `#fragment`: the path of its
  address, decoded, followed by `-<id>` once an admin decided to import that page as new beside
  the site's page at that path (`"slug_taken"`), as `attrs/2` writes it. A link whose page has no
  address of its own, and every other link, is kept as it is. The admins' decisions are read from
  the pages' items (`MishkaCmsMigration.MigrationItem`) with one query, as `context`'s admin.
  """
  @spec relinked(String.t(), map() | nil, Target.context()) :: String.t()
  def relinked(html, pages, context) when is_map(pages) and map_size(pages) > 0 do
    items = items(pages, context)

    CmsMedia.moved(
      html,
      for(
        {old, %{"link" => link, "id" => id}} <- pages,
        new = link |> written_path(items[id]) |> pointed_at(old),
        into: %{},
        do: {old, new}
      )
    )
  end

  def relinked(html, _pages, _context), do: html

  @doc """
  The path the page whose address at the source is `link` is written at, as `attrs/2` writes it:
  the path of its address, decoded, followed by `-<source id>` once an admin decided to import it
  as new beside the site's page at that path (`"slug_taken"` in the `decisions` of `item`, the
  page's `MishkaCmsMigration.MigrationItem`, or `nil` for a page no run has met). `nil` for an
  address with no path of its own, such as a draft's `/?page_id=30`.
  """
  @spec written_path(String.t() | nil, map() | nil) :: String.t() | nil
  def written_path(link, %{source_id: id, source_slug: slug, decisions: decisions}),
    do: link |> served() |> decoded() |> placed(id, slug, decisions["slug_taken"])

  def written_path(link, nil), do: link |> served() |> decoded()

  defp items(pages, context),
    do:
      context.source_host
      |> MishkaCmsMigration.items_by_sources!(
        "page",
        pages |> Map.values() |> Enum.map(& &1["id"]) |> Enum.uniq(),
        actor: context.actor,
        tenant: context.site_id
      )
      |> Map.new(&{&1.source_id, &1})

  defp pointed_at(nil, _old), do: nil

  defp pointed_at(path, old),
    do:
      old
      |> String.trim()
      |> URI.parse()
      |> then(&URI.to_string(%URI{path: path, query: query(&1), fragment: &1.fragment}))

  defp query(%URI{path: path}) when path in [nil, "", "/"], do: nil
  defp query(%URI{query: query}), do: query

  defp addresses(item, path, context),
    do:
      PageEditions.urls(
        %{path: path, language: Editions.language(item, context), extra: %{}},
        context.site_id,
        @compared
      )

  defp stored_paths({_item, path, addresses}, context) do
    primary = Languages.primary(context.site_id)
    [path | addresses] ++ Enum.map(addresses, &prefixed(&1, primary))
  end

  defp prefixed("/", primary), do: "/" <> primary
  defp prefixed(address, primary), do: "/" <> primary <> address

  defp taken([], _context), do: []

  defp taken(paths, context) do
    [captured, globbed] = Enum.map([":", "*"], &(&1 <> Languages.capture()))

    Page
    |> Ash.Query.filter(path in ^paths or contains(path, ^captured) or contains(path, ^globbed))
    |> Ash.Query.select([:id, :path, :language, :extra, :updated_at])
    |> Read.call(context)
  end

  defp answering(pages, path, addresses, site_id),
    do:
      Enum.find(pages, &(&1.path == path)) ||
        Enum.find(pages, &answers?(&1, addresses, site_id))

  defp answers?(page, addresses, site_id),
    do: page |> PageEditions.urls(site_id, @compared) |> Enum.any?(&(&1 in addresses))

  defp held(page, "keep"), do: {:connected, page}
  defp held(_page, "import"), do: nil
  defp held(_page, nil), do: {:undecided, "slug_taken"}

  defp placed("/", id, slug, "import"), do: decoded("/" <> (slug || "page") <> "-" <> id)
  defp placed(path, id, _slug, "import") when is_binary(path), do: path <> "-" <> id
  defp placed(path, _id, _slug, _decision), do: path

  defp active?(item, %{options: %{pages: "publish"}}), do: Status.call(item) == "publish"
  defp active?(_item, _context), do: false

  defp drafted(status) when status in @drafted, do: "draft_from_" <> status
  defp drafted(_status), do: nil

  defp noted([]), do: nil
  defp noted(notes), do: Enum.join(notes, "; ")

  defp path(item), do: item |> address() |> decoded()

  defp address(%Item{attrs: attrs} = item),
    do: Enum.find_value([attrs["link"], permalink(item)], &served/1)

  defp permalink(%Item{extra: %{"permalink_template" => url}} = item) when is_binary(url),
    do: item |> slug() |> filled(url)

  defp permalink(_item), do: nil

  defp slug(%Item{attrs: attrs, extra: extra}),
    do: Enum.find([attrs["slug"], extra["generated_slug"]], &(is_binary(&1) and &1 != ""))

  defp filled(nil, _url), do: nil
  defp filled(slug, url), do: String.replace(url, "%pagename%", slug)

  defp served(url) when is_binary(url), do: url |> URI.parse() |> served_path()
  defp served(_no_url), do: nil

  defp served_path(%URI{path: "/" <> _ = path, query: nil}), do: trimmed(path)
  defp served_path(_other), do: nil

  defp trimmed(path), do: path |> String.trim_trailing("/") |> root()

  defp root(""), do: "/"
  defp root(path), do: path

  # A path as the core stores and matches it, its escapes decoded and in NFC: WordPress keeps a
  # Persian slug percent-encoded, and the page keeps it as it reads, `/fa/وردپرس`.
  defp decoded(nil), do: nil

  defp decoded(path) do
    case Redirects.normalize_path(path) do
      {:ok, decoded} -> decoded
      :error -> path
    end
  end

  defp template(item, context),
    do:
      ~s(<div phx-no-curly-interpolation>) <>
        (item
         |> Item.html()
         |> Scripts.removed(item, context)
         |> Frames.playable(context)
         |> relinked(item.attrs["pages"], context)
         |> CmsMedia.relinked(item.attrs["media"], context)
         |> Html.fragment!()
         |> LazyHTML.to_html()
         |> eex_free()) <>
        "</div>"

  defp eex_free(html), do: String.replace(html, "<%", "&lt;%")
end
