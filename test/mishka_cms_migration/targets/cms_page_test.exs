# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Targets.CmsPageTest do
  @moduledoc """
  A WordPress site's pages moved into the CMS's pages, against what the seeded WordPress answered:
  what a dry run plans, where an import writes each page and whether it is live, which page the site
  keeps as its own, what a second run does, and that a page's content is written as text and markup
  the page can never run. A row the seeded WordPress has no case for (a slug in another script, a
  hostile paragraph) comes from the fake source.
  """
  use MishkaCmsMigration.DataCase, async: false

  import MishkaCmsMigration.Test.WordPress, only: [stub!: 0, recorded: 1]

  alias MishkaCmsCore.Runtime.Authoring.Tree
  alias MishkaCmsCore.Runtime.{Page, Seo}
  alias MishkaCmsCore.Settings
  alias MishkaCmsMigration.MigrationRun
  alias MishkaCmsMigration.Source.Item
  alias MishkaCmsMigration.Targets.CmsPage

  @connection %{"url" => "http://localhost:8089", "user" => "admin"}
  @admin ["admin:dashboard:migration", "admin:dashboard:runtime:page"]

  @paths %{
    "22" => "/",
    "23" => "/blog",
    "24" => "/about",
    "25" => "/about/team",
    "26" => "/about/team/leadership",
    "27" => "/docs",
    "28" => "/docs/getting-started",
    "29" => "/contact",
    "3" => "/privacy-policy",
    "30" => "/coming-soon",
    "31" => "/internal-notes"
  }
  @published ~w(22 23 24 25 26 27 28 29)

  # One default import of the recorded site for the module, which the tests that start from it
  # share; each test's own writes are rolled back (`MishkaCmsMigration.DataCase.shared_fixture/1`).
  setup_all do
    shared_fixture(fn ->
      stub!()
      site = create_site!()
      admin = migration_admin!(site, @admin)
      %{imported: %{site: site, admin: admin, run: imported!(site, admin)}}
    end)
  end

  setup do
    stub!()
    site = create_site!()
    %{site: site, admin: migration_admin!(site, @admin)}
  end

  defp wordpress_run!(site, admin, options \\ %{}) do
    %{source: "wordpress", connection: @connection, secret: "app password", options: options}
    |> MishkaCmsMigration.create_run!(actor: admin, tenant: site.id)
  end

  defp imported!(site, admin, options \\ %{}),
    do: site |> wordpress_run!(admin, options) |> dry_run!(admin) |> import!(admin)

  defp counts(run) do
    run.report.kinds
    |> Enum.find(&(&1.kind == "page"))
    |> Map.take(MishkaCmsMigration.Report.outcomes())
  end

  defp outcomes(run) do
    for %{kind: "page"} = entry <- run.report.entries,
        into: %{},
        do: {entry.source_id, {entry.outcome, entry.reason}}
  end

  defp code(reason), do: reason |> String.split(":", parts: 2) |> hd()

  defp pages(site),
    do: Page |> Ash.read!(tenant: site.id, authorize?: false) |> Map.new(&{&1.path, &1})

  defp by_source(pages), do: Map.new(@paths, fn {id, path} -> {id, pages[path]} end)

  defp decide!(site, admin, source_id, choice),
    do:
      MishkaCmsMigration.MigrationItem
      |> Ash.read!(tenant: site.id, authorize?: false)
      |> Enum.find(&(&1.source_kind == "page" and &1.source_id == source_id))
      |> MishkaCmsMigration.decide_item!(choice, actor: admin, tenant: site.id)

  defp fake_pages!(site, admin, rows) do
    for {plugin, event} <- fake_plugins(), do: register_plugin!(plugin, event)
    migrate!(site, admin, %{"page" => rows})
  end

  defp row(id, fields),
    do:
      Map.merge(
        %{
          "id" => id,
          "title" => "Page #{id}",
          "slug" => "page-#{id}",
          "permalink_template" => "http://old.example.com/%pagename%/",
          "content" => [%{"html" => "<p>Page #{id}</p>"}]
        },
        fields
      )

  defp change_in_wordpress! do
    Repo.query!(
      "UPDATE mishka_cms_migration_items SET content_hash = 'changed' WHERE source_kind = 'page'"
    )
  end

  defp rendered(template) do
    quoted =
      Phoenix.LiveView.TagEngine.compile(template,
        line: 1,
        indentation: 0,
        file: "page",
        caller: __ENV__,
        trim: true,
        tag_handler: Phoenix.LiveView.HTMLEngine
      )

    {rendered, _binding} = Code.eval_quoted(quoted, [assigns: %{}], __ENV__)
    rendered |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
  end

  describe "a dry run" do
    test "plans every page at its old path, says which are not live at the source, and writes nothing in the CMS",
         %{site: site, admin: admin} do
      run = site |> wordpress_run!(admin) |> dry_run!(admin)

      assert counts(run) ==
               %{
                 created: length(recorded("pages")),
                 updated: 0,
                 skipped: 0,
                 failed: 0,
                 undecided: 0
               }

      assert %{"31" => {:created, "draft_from_private"}, "3" => {:created, nil}} = outcomes(run)
      assert pages(site) == %{}
      assert imported_items(site) == []
    end

    test "leaves a page whose path the site has for an admin's decision, and writes nothing in the CMS",
         %{site: site, admin: admin} do
      create_page!(site_id: site.id, path: "/contact")
      run = site |> wordpress_run!(admin) |> dry_run!(admin)

      assert %{"29" => {:undecided, "slug_taken"}, "24" => {:created, nil}} = outcomes(run)
      assert counts(run).undecided == 1
      assert map_size(pages(site)) == 1
    end
  end

  describe "an import as drafts" do
    test "writes every page at its old path, nested as WordPress nests it, and none of them live",
         %{site: site, admin: admin} do
      other = create_site!()
      run = imported!(site, admin)
      pages = pages(site)

      assert counts(run) ==
               %{
                 created: length(recorded("pages")),
                 updated: 0,
                 skipped: 0,
                 failed: 0,
                 undecided: 0
               }

      assert pages |> Map.keys() |> Enum.sort() == @paths |> Map.values() |> Enum.sort()
      assert pages |> Map.values() |> Enum.all?(&(&1.active == false))
      assert pages["/about/team/leadership"].title == "Leadership"
      assert pages["/privacy-policy"].title == "Privacy Policy"
      assert pages(other) == %{}
    end

    test "writes each page in the site's language, in the site's layout, for the builder to open",
         %{site: site, admin: admin} do
      layout = create_layout!(site_id: site.id, name: "site-main")
      imported!(site, admin)
      pages = pages(site)

      assert pages |> Map.values() |> Enum.map(& &1.language) |> Enum.uniq() ==
               [MishkaCmsCore.Runtime.Languages.primary(site.id)]

      assert pages |> Map.values() |> Enum.map(& &1.layout_id) |> Enum.uniq() == [layout.id]

      for {_path, page} <- pages do
        assert {:ok, %Tree{roots: [_wrapper]}} = Tree.parse(page.template)
      end
    end
  end

  describe "an import live at the old addresses" do
    test "puts the published pages live, and the others not, saying why", %{
      site: site,
      admin: admin
    } do
      run = imported!(site, admin, %{pages: "publish"})
      pages = site |> pages() |> by_source()

      assert counts(run).created == length(recorded("pages"))
      assert for({id, %{active: true}} <- pages, do: id) |> Enum.sort() == Enum.sort(@published)
      assert %{"3" => {:created, nil}, "31" => {:created, "draft_from_private"}} = outcomes(run)
      assert %{active: false} = pages["31"]
    end

    test "keeps the bodies WordPress gave, and the blocks nobody converted as text", %{
      site: site,
      admin: admin
    } do
      run = imported!(site, admin, %{pages: "publish"})
      pages = site |> pages() |> by_source()

      assert {:created, "unconverted: core/latest-posts"} = outcomes(run)["22"]

      home = LazyHTML.from_fragment(pages["22"].template)
      assert home |> LazyHTML.query("h1") |> LazyHTML.text() == "Welcome to the Mishka Test Blog"
      assert home |> LazyHTML.query("a") |> LazyHTML.attribute("href") |> length() == 2
    end
  end

  describe "a page the site has" do
    test "is kept as it is, and the WordPress page at its path waits for an admin's decision", %{
      site: site,
      admin: admin
    } do
      own = create_page!(site_id: site.id, path: "/contact", title: "Our own contact")
      run = imported!(site, admin)

      assert %{"29" => {:undecided, "slug_taken"}} = outcomes(run)
      assert counts(run) == %{created: 10, updated: 0, skipped: 0, failed: 0, undecided: 1}

      kept = pages(site)["/contact"]
      assert {kept.id, kept.title, kept.template} == {own.id, "Our own contact", own.template}
    end

    test "leaves out the pages under one that waits, which the walk does for any item whose parent is not imported",
         %{site: site, admin: admin} do
      create_page!(site_id: site.id, path: "/docs")
      dry = site |> wordpress_run!(admin) |> dry_run!(admin)
      run = import!(dry, admin)

      for planned <- [dry, run] do
        assert %{
                 "27" => {:undecided, "slug_taken"},
                 "28" => {:skipped, "parent_undecided: Docs (#27)"}
               } = outcomes(planned)
      end

      refute is_map_key(pages(site), "/docs/getting-started")
    end

    test "a page two levels under one that waits names its own parent, which waits on that one",
         %{site: site, admin: admin} do
      create_page!(site_id: site.id, path: "/about")
      run = imported!(site, admin)

      assert %{
               "24" => {:undecided, "slug_taken"},
               "25" => {:skipped, "parent_undecided: About (#24)"},
               "26" => {:skipped, "parent_missing: Team (#25)"}
             } = outcomes(run)

      assert unmarked(MigrationRun.reason_label("parent_missing: Team (#25)", "page")) =~
               "Team (#25) is not imported yet: import it first"
    end

    test "Connect to the existing record keeps the site's page, and writes the pages under it",
         %{site: site, admin: admin} do
      own = create_page!(site_id: site.id, path: "/docs", title: "Our own docs")
      site |> wordpress_run!(admin) |> dry_run!(admin)
      decide!(site, admin, "27", "keep")

      run = imported!(site, admin)

      assert %{"27" => {:skipped, "connected"}, "28" => {:created, _unconverted}} = outcomes(run)
      assert pages(site)["/docs"].title == "Our own docs"
      assert pages(site)["/docs"].updated_at == own.updated_at
      assert is_map_key(pages(site), "/docs/getting-started")
    end

    test "Import as new writes the WordPress page beside the site's own at another path, and says so",
         %{site: site, admin: admin} do
      own = create_page!(site_id: site.id, path: "/contact", title: "Our own contact")
      home = create_page!(site_id: site.id, path: "/", title: "Our own home")
      site |> wordpress_run!(admin) |> dry_run!(admin)
      for id <- ["29", "22"], do: decide!(site, admin, id, "import")

      run = site |> wordpress_run!(admin) |> dry_run!(admin)
      assert {:created, "another_slug" <> _unconverted} = outcomes(run)["29"]

      run = import!(run, admin)
      pages = pages(site)

      for id <- ["29", "22"],
          do: assert({:created, "another_slug" <> _unconverted} = outcomes(run)[id])

      assert pages["/contact-29"].title == "Contact"
      assert {pages["/contact"].id, pages["/"].id} == {own.id, home.id}
      assert [moved_home] = pages |> Map.keys() |> Enum.filter(&String.ends_with?(&1, "-22"))
      assert moved_home =~ ~r{\A/[a-z0-9-]+-22\z}
    end

    test "answered by a pattern, as the Blog's /:lang/blog answers /blog, waits for a decision, live or as a draft, and never fails",
         %{site: site, admin: admin} do
      create_page!(
        site_id: site.id,
        path: "/:lang/blog",
        extra: %{"serves_all_languages" => true}
      )

      assert %{"23" => {:undecided, "slug_taken"}} = site |> imported!(admin) |> outcomes()

      assert %{"23" => {:undecided, "slug_taken"}} =
               site |> imported!(admin, %{pages: "publish"}) |> outcomes()

      refute is_map_key(pages(site), "/blog")
    end

    test "answered by the site's /:lang/about, the About page waits for Connect or Import as new, and each holds",
         %{site: site, admin: admin} do
      own =
        create_page!(
          site_id: site.id,
          path: "/:lang/about",
          title: "Our own about",
          language: MishkaCmsCore.Runtime.Languages.primary(site.id),
          active: true
        )

      run = imported!(site, admin, %{pages: "publish"})

      assert %{
               "24" => {:undecided, "slug_taken"},
               "25" => {:skipped, "parent_undecided: About (#24)"}
             } = outcomes(run)

      refute run |> outcomes() |> Map.values() |> Enum.any?(&match?({:failed, _reason}, &1))

      decide!(site, admin, "24", "keep")
      assert %{"24" => {:skipped, "connected"}} = site |> imported!(admin) |> outcomes()
      assert pages(site)["/:lang/about"].id == own.id
      refute is_map_key(pages(site), "/about")

      other = create_site!()
      other_admin = migration_admin!(other, @admin)

      create_page!(
        site_id: other.id,
        path: "/:lang/about",
        language: MishkaCmsCore.Runtime.Languages.primary(other.id),
        active: true
      )

      other |> wordpress_run!(other_admin) |> dry_run!(other_admin)
      decide!(other, other_admin, "24", "import")

      assert %{"24" => {:created, "another_slug" <> _unconverted}} =
               other |> imported!(other_admin, %{pages: "publish"}) |> outcomes()

      assert %{active: true} = pages(other)["/about-24"]
    end

    test "is found whether or not it is live, and a later run writes the page once the path is free",
         %{site: site, admin: admin} do
      own = create_page!(site_id: site.id, path: "/contact", active: false)
      assert %{"29" => {:undecided, "slug_taken"}} = site |> imported!(admin) |> outcomes()

      own |> Ash.destroy!(actor: admin, tenant: site.id)
      assert %{"29" => {:created, _unconverted}} = site |> imported!(admin) |> outcomes()
      assert Map.has_key?(pages(site), "/contact")
    end
  end

  describe "a second run" do
    test "skips every page WordPress did not change as unchanged, and writes no second copy", %{
      imported: %{site: site, admin: admin}
    } do
      again = imported!(site, admin)

      assert counts(again) ==
               %{
                 created: 0,
                 updated: 0,
                 skipped: length(recorded("pages")),
                 failed: 0,
                 undecided: 0
               }

      assert again |> outcomes() |> Map.values() |> Enum.uniq() == [{:skipped, "unchanged"}]
      assert map_size(pages(site)) == length(recorded("pages"))
    end

    test "writes over what WordPress changed, the choice to go live included, and keeps a page an admin edited",
         %{imported: %{site: site, admin: admin}} do
      about = pages(site)["/about"]

      about
      |> Ash.Changeset.for_update(:update, %{title: "About, edited"},
        actor: admin,
        tenant: site.id
      )
      |> Ash.update!()

      change_in_wordpress!()
      third = imported!(site, admin, %{pages: "publish"})

      assert counts(third) ==
               %{
                 created: 0,
                 updated: length(recorded("pages")) - 1,
                 skipped: 1,
                 failed: 0,
                 undecided: 0
               }

      assert %{"24" => {:skipped, "edited_in_cms"}} = outcomes(third)
      pages = pages(site)
      assert pages["/about"].title == "About, edited"
      assert pages["/about"].id == about.id
      assert pages["/contact"].active
    end
  end

  describe "an address" do
    test "in another script is kept as it reads, decoded, so the page answers its old address",
         %{site: site, admin: admin} do
      run =
        fake_pages!(site, admin, [
          row(1, %{
            "slug" => "Café-Crème",
            "permalink_template" => "http://old.example.com/about/%pagename%/"
          }),
          row(2, %{
            "slug" => "x",
            "permalink_template" =>
              "http://old.example.com/fa/%D8%AF%D8%A7%D8%B3%D8%AA%D8%A7%D9%86-%D9%85%D8%A7/%pagename%/"
          }),
          row(3, %{
            "slug" => "%d8%af%d8%a7%d8%b3%d8%aa%d8%a7%d9%86-%d9%85%d8%a7",
            "permalink_template" => "http://old.example.com/fa/%pagename%/"
          })
        ])

      assert %{"1" => {:created, nil}, "2" => {:created, nil}, "3" => {:created, nil}} =
               outcomes(run)

      assert pages(site) |> Map.keys() |> Enum.sort() ==
               ["/about/Café-Crème", "/fa/داستان-ما", "/fa/داستان-ما/x"]
    end

    test "of a draft WordPress gave no slug yet comes from the slug it would generate", %{
      site: site,
      admin: admin
    } do
      run =
        fake_pages!(site, admin, [
          row(1, %{"slug" => "", "generated_slug" => "my-draft", "title" => "My draft"})
        ])

      assert counts(run).created == 1
      assert Map.keys(pages(site)) == ["/my-draft"]
    end
  end

  describe "a page not live at the source" do
    test "is told apart by why, and a page behind a password is one of them", %{
      site: site,
      admin: admin
    } do
      run =
        fake_pages!(site, admin, [
          row(1, %{"password" => "secret"}),
          row(2, %{"password" => ""})
        ])

      assert %{"1" => {:created, "draft_from_password"}, "2" => {:created, nil}} = outcomes(run)
    end

    test "that WordPress holds pending or scheduled is not live either" do
      for {status, note} <- [
            {"pending", "draft_from_pending"},
            {"future", "draft_from_future"},
            {"draft", nil},
            {"publish", nil}
          ] do
        {:ok, item} =
          Item.build(%{kind: "page", source_id: 1, title: "T", attrs: %{"status" => status}})

        assert CmsPage.note(item, %{}) == note
      end
    end
  end

  describe "files" do
    test "an import points a page's images and links to the site's files at their Media files, and keeps its other links",
         %{site: site} do
      admin = migration_admin!(site, @admin ++ ["admin:dashboard:runtime:media"])
      imported!(site, admin)

      media =
        MishkaCmsCore.Runtime.Media
        |> Ash.read!(tenant: site.id, authorize?: false)
        |> Map.new(&{&1.name, &1.relative_path})

      pages = pages(site)
      team = LazyHTML.from_fragment(pages["/about/team"].template)
      docs = LazyHTML.from_fragment(pages["/docs"].template)
      hrefs = docs |> LazyHTML.query("a") |> LazyHTML.attribute("href")

      assert team |> LazyHTML.query("img") |> LazyHTML.attribute("src") |> Enum.sort() ==
               Enum.sort([media["avatar-nadia"], media["avatar-omid"], media["avatar-shahryar"]])

      assert media["guide"] in hrefs
    end
  end

  describe "SEO" do
    test "an import keeps what Yoast SEO kept for a page as its SEO tags, its share image at its Media file",
         %{site: site} do
      admin = migration_admin!(site, @admin ++ ["admin:dashboard:runtime:media"])
      imported!(site, admin)

      cover =
        MishkaCmsCore.Runtime.Media
        |> Ash.read!(tenant: site.id, authorize?: false)
        |> Enum.find(&(&1.name == "cover"))

      pages = pages(site)
      about = Seo.stored_tags(pages["/about"].seo_tags)

      assert Seo.tag_value(about, "title") == "About the Mishka Test Blog"
      assert Seo.tag_value(about, "description") =~ "Who writes the Mishka Test Blog"
      assert Seo.tag_value(about, "og:image") == cover.relative_path
      assert Seo.tag_value(Seo.stored_tags(pages["/docs"].seo_tags), "title") =~ "Guides"
      assert pages["/"].seo_tags == []
    end
  end

  describe "a head tag the core refuses" do
    test "is left out and the page is still imported, the report naming it", %{
      site: site,
      admin: admin
    } do
      seo = %{"description" => "Kept", "canonical" => "javascript:alert(1)"}

      run = fake_pages!(site, admin, [row(1, %{"seo" => seo})])

      assert %{"1" => {:created, ~s|head_tags_left_out: <link href="javascript:alert(1)">|}} =
               outcomes(run)

      tags = Seo.stored_tags(pages(site)["/page-1"].seo_tags)

      assert Seo.tag_value(tags, "description") == "Kept"
      refute Seo.tag_value(tags, "canonical")
    end
  end

  describe "links to pages" do
    defp relink_context(site, admin),
      do: %{source_host: "localhost:8089", actor: admin, site_id: site.id}

    defp hrefs(page),
      do:
        page.template
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("a")
        |> LazyHTML.attribute("href")

    test "an import points a page's links to the site's other pages at the paths they are written at",
         %{imported: %{site: site}} do
      pages = pages(site)

      assert "/about/team" in hrefs(pages["/about"])
      assert "/contact" in hrefs(pages["/about"])
      assert ["/blog", "/docs"] -- hrefs(pages["/"]) == []
      assert "/docs/getting-started" in hrefs(pages["/docs"])

      old_site =
        for page <- Map.values(pages), href <- hrefs(page), href =~ "localhost:8089", do: href

      assert Enum.all?(old_site, &(&1 =~ "/wp-content/uploads/"))
    end

    test "a link to a page imported as new beside the site's own goes to the path it was written at",
         %{site: site, admin: admin} do
      own = create_page!(site_id: site.id, path: "/contact", title: "Our own contact")
      site |> wordpress_run!(admin) |> dry_run!(admin)
      decide!(site, admin, "29", "import")

      imported!(site, admin)
      pages = pages(site)

      assert "/contact-29" in hrefs(pages["/about"])
      refute "/contact" in hrefs(pages["/about"])
      assert "/about/team" in hrefs(pages["/about"])
      assert pages["/contact"].id == own.id
    end

    test "a link keeps its query and fragment, and goes to the path however it was written",
         %{site: site, admin: admin} do
      html =
        ~s(<a href="http://localhost:8089/contact/?ref=nav#form">a</a>) <>
          ~s(<a href="/about/team/">b</a>) <>
          ~s(<a href="http://localhost:8089/?page_id=25&amp;x=1#staff">c</a>) <>
          ~s(<a href="http://localhost:8089/%d9%88%d8%b1%d8%af%d9%be%d8%b1%d8%b3/">d</a>)

      team = %{"link" => "http://localhost:8089/about/team/", "id" => "25"}

      pages = %{
        "http://localhost:8089/contact/?ref=nav#form" => %{
          "link" => "http://localhost:8089/contact/",
          "id" => "29"
        },
        "/about/team/" => team,
        "http://localhost:8089/?page_id=25&x=1#staff" => team,
        "http://localhost:8089/%d9%88%d8%b1%d8%af%d9%be%d8%b1%d8%b3/" => %{
          "link" => "http://localhost:8089/%d9%88%d8%b1%d8%af%d9%be%d8%b1%d8%b3/",
          "id" => "40"
        }
      }

      assert html
             |> CmsPage.relinked(pages, relink_context(site, admin))
             |> LazyHTML.from_fragment()
             |> LazyHTML.query("a")
             |> LazyHTML.attribute("href") ==
               [
                 "/contact?ref=nav#form",
                 "/about/team",
                 "/about/team#staff",
                 "/وردپرس"
               ]
    end

    test "a link to a page with no address of its own yet, and any other link, is kept as it is",
         %{site: site, admin: admin} do
      html =
        ~s(<a href="http://localhost:8089/?page_id=30">a</a>) <>
          ~s(<a href="http://localhost:8089/category/news/">b</a>) <>
          ~s(<a href="https://elixir-lang.org/">c</a>)

      pages = %{
        "http://localhost:8089/?page_id=30" => %{
          "link" => "http://localhost:8089/?page_id=30",
          "id" => "30"
        }
      }

      context = relink_context(site, admin)

      assert CmsPage.relinked(html, pages, context) == html
      assert CmsPage.relinked(html, %{}, context) == html
      assert CmsPage.relinked(html, nil, context) == html
    end
  end

  describe "a page's videos" do
    test "an import allows the YouTube or Vimeo player its content frames, and no other origin",
         %{
           site: site
         } do
      admin = migration_admin!(site, @admin ++ ["admin:dashboard:setting"])

      html =
        ~s(<figure><iframe src="https://player.vimeo.com/video/76979871"></iframe></figure>) <>
          ~s(<iframe src="https://maps.example.com/embed?q=1"></iframe>)

      run = fake_pages!(site, admin, [row(1, %{"content" => [%{"html" => html}]})])

      assert outcomes(run)["1"] == {:created, "frames_allowed: https://player.vimeo.com"}
      assert Settings.get("security.frame_origins", [], site.id) == ["https://player.vimeo.com"]
    end

    test "an admin who may not allow the player leaves the page for a decision, and Import without the player writes it without",
         %{site: site, admin: admin} do
      html =
        ~s(<figure><iframe src="https://player.vimeo.com/video/76979871"></iframe></figure>) <>
          ~s(<iframe src="https://maps.example.com/embed?q=1"></iframe>)

      rows = [row(1, %{"content" => [%{"html" => html}]})]
      run = fake_pages!(site, admin, rows)

      assert outcomes(run)["1"] == {:undecided, "player_not_allowed"}
      assert pages(site) == %{}

      decide!(site, admin, "1", "keep")

      assert outcomes(migrate!(site, admin, %{"page" => rows}))["1"] ==
               {:skipped, "waits_for_admin"}

      decide!(site, admin, "1", "import")
      run = migrate!(site, admin, %{"page" => rows})

      assert outcomes(run)["1"] == {:created, "player_left_out"}
      assert [page] = Map.values(pages(site))
      refute page.template =~ "player.vimeo.com"
      assert page.template =~ "maps.example.com"
      assert Settings.get("security.frame_origins", [], site.id) == []
    end

    test "a dry run plans a page an import wrote before for a decision once WordPress gives it a player the admin may not allow",
         %{site: site, admin: admin} do
      assert {:created, nil} = outcomes(fake_pages!(site, admin, [row(1, %{})]))["1"]

      player = ~s(<iframe src="https://player.vimeo.com/video/76979871"></iframe>)
      rows = [row(1, %{"content" => [%{"html" => player}]})]
      run = site |> create_run!(admin, %{"page" => rows}) |> dry_run!(admin)

      assert outcomes(run)["1"] == {:undecided, "player_not_allowed"}
      assert outcomes(import!(run, admin))["1"] == {:undecided, "player_not_allowed"}
      refute pages(site)["/page-1"].template =~ "vimeo"
    end
  end

  describe "content" do
    @hostile """
    <p>Total: {send(self(), :curly)} and <%= send(self(), :eex) %></p>\
    <pre><code>fn x -> {x} end</code></pre>\
    <img src="a.png" title="<%= send(self(), :attribute) %> {send(self(), :curly_attribute)}">\
    <script>var t = "<%= send(self(), :script) %>"; var o = {a: 1};</script>\
    <!-- <%= send(self(), :comment) %> -->\
    <p>after</p></div><div>outside\
    """

    test "with a { or a <% in it neither breaks the page nor runs, its script kept as trusted", %{
      site: site,
      admin: admin
    } do
      rows = [row(1, %{"content" => [%{"html" => @hostile}]})]
      assert outcomes(fake_pages!(site, admin, rows))["1"] == {:undecided, "scripts: script"}

      decide!(site, admin, "1", "trust")
      run = migrate!(site, admin, %{"page" => rows})

      assert counts(run).created == 1
      [page] = Map.values(pages(site))

      refute page.template =~ "<%"
      assert {:ok, %Tree{roots: [_wrapper]}} = Tree.parse(page.template)

      html = rendered(page.template)

      for ran <- [:curly, :eex, :attribute, :curly_attribute, :script, :comment],
          do: refute_received(^ran)

      assert html =~ "{send(self(), :curly)}"
      assert html =~ "{x}"
      assert html =~ "{a: 1}"
      assert html =~ "&lt;%= send(self(), :eex)"
    end

    test "with an attribute HEEx would read as code fails that page alone, and writes no page for it",
         %{site: site, admin: admin} do
      run =
        fake_pages!(site, admin, [
          row(1, %{"content" => [%{"html" => ~s(<div :if="true">hidden</div>)}]}),
          row(2, %{})
        ])

      assert %{"1" => {:failed, _reason}, "2" => {:created, nil}} = outcomes(run)
      assert Map.keys(pages(site)) == ["/page-2"]
    end

    test "that an unconverted block leaves as text with braces is shown as it was", %{
      imported: %{site: site}
    } do
      template = site |> pages() |> Map.fetch!("/") |> Map.fetch!(:template)

      assert rendered(template) =~ "wp:latest-posts {&quot;postsToShow&quot;:3"
    end
  end

  describe "an admin who may not write pages" do
    test "fails the pages with the CMS's refusal and leaves out the ones under them, and writes none",
         %{site: site} do
      admin = migration_admin!(site, ["admin:dashboard:migration"])
      run = imported!(site, admin)

      assert %{created: 0, updated: 0} = counts(run)

      assert run
             |> outcomes()
             |> Enum.map(fn {_id, {outcome, reason}} -> {outcome, code(reason)} end)
             |> Enum.uniq()
             |> Enum.sort() == [{:failed, "forbidden"}, {:skipped, "parent_missing"}]

      assert pages(site) == %{}
    end
  end
end
