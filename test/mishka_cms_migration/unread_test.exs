# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.UnreadTest do
  @moduledoc """
  An item whose HTML `MishkaCmsMigration.Html` does not read waits for an admin's decision, in the dry run too, and the others
  are imported: nothing of it reaches the site. Posts, comments and menus come from what the seeded WordPress answered, with a
  text of one of them nested too deeply; a part of a page with no item of its own is left out, and the run names it.
  """
  use MishkaCmsMigration.DataCase, async: false

  import MishkaCmsMigration.Test.WordPress, only: [stub!: 1, recorded: 1]

  alias MishkaBlog.{BlogPost, Comment}
  alias MishkaCmsCore.Runtime.Page
  alias MishkaCmsMigration.{MigrationItem, MigrationRun}
  alias MishkaCmsMigration.Sources.WordPress

  @admin [
    "admin:dashboard:migration",
    "admin:dashboard:runtime:page",
    "admin:dashboard:runtime:layout",
    "admin:dashboard:blog:post",
    "admin:dashboard:blog:comment",
    "admin:dashboard:runtime:media",
    "admin:dashboard:setting"
  ]
  @deep String.duplicate("<div>", 2_000) <>
          ~s|<p onclick="x()">Hidden words</p><script>x()</script>|
  @unread "unread: depth"

  setup do
    site = create_site!()
    for {plugin, event} <- fake_plugins(), do: register_plugin!(plugin, event)
    %{site: site, admin: migration_admin!(site, @admin)}
  end

  defp json(rows), do: {"application/json", Jason.encode!(rows)}

  defp wordpress!(site, admin) do
    %{
      source: "wordpress",
      connection: %{"url" => "http://localhost:8089", "user" => "admin"},
      secret: "app password",
      options: %{}
    }
    |> MishkaCmsMigration.create_run!(actor: admin, tenant: site.id)
    |> dry_run!(admin)
  end

  defp outcomes(run, kind),
    do:
      for(
        %{kind: ^kind} = entry <- run.report.entries,
        into: %{},
        do: {entry.source_id, {entry.outcome, entry.reason}}
      )

  defp item(site, kind, id),
    do:
      MigrationItem
      |> Ash.read!(tenant: site.id, authorize?: false)
      |> Enum.find(&(&1.source_kind == kind and &1.source_id == id))

  defp decide!(site, admin, kind, id, choice),
    do:
      site
      |> item(kind, id)
      |> MishkaCmsMigration.decide_item!(choice, actor: admin, tenant: site.id)

  defp page(id, html),
    do: %{
      "id" => id,
      "title" => "Page #{id}",
      "slug" => "page-#{id}",
      "permalink_template" => "http://old.example.com/%pagename%/",
      "content" => [%{"html" => html}]
    }

  defp pages(site),
    do: Page |> Ash.read!(tenant: site.id, authorize?: false) |> Enum.map(& &1.template)

  test "one post that cannot be read waits among the others, which are imported", %{
    site: site,
    admin: admin
  } do
    [post | others] = recorded("posts")
    id = to_string(post["id"])
    stub!(%{"/wp-json/wp/v2/posts" => json([put_in(post, ["content", "raw"], @deep) | others])})
    run = wordpress!(site, admin)

    assert outcomes(run, "post")[id] == {:undecided, @unread}
    assert %{plan: :undecided, plan_reason: @unread} = item(site, "post", id)

    assert unmarked(MigrationRun.reason_label(@unread, "post")) ==
             "The text of this post is nested too deeply to be read"

    done = import!(run, admin)
    assert {{:undecided, @unread}, written} = done |> outcomes("post") |> Map.pop(id)
    assert written |> Map.values() |> Enum.count(&match?({:created, _note}, &1)) > 0

    posts = Ash.read!(BlogPost, tenant: site.id, authorize?: false)
    refute post["slug"] in Enum.map(posts, & &1.slug)
    refute Enum.any?(posts, &(inspect(&1, limit: :infinity) =~ "Hidden words"))
    assert %{target_id: nil, title: title} = item(site, "post", id)
    assert title == post["title"]["raw"]
  end

  test "a page that is too large waits, and is imported once it is repaired at the source", %{
    site: site,
    admin: admin
  } do
    large = "<p>" <> String.duplicate("a", 5_000_000)
    rows = %{"page" => [page(1, large), page(2, "<p>Blue</p>")]}
    run = migrate!(site, admin, rows)

    assert %{"1" => {:undecided, "unread: size"}, "2" => {:created, _note}} =
             outcomes(run, "page")

    assert [template] = pages(site)
    assert template =~ "Blue"

    assert MigrationItem.decision_options(%{
             form: %Phoenix.HTML.Form{data: item(site, "page", "1")}
           }) == [
             {"Wait, to repair it at the source and read it again", "keep"},
             {"Leave it out", "leave_out"}
           ]

    assert unmarked(MigrationRun.reason_label("unread: size", "page")) ==
             "The text of this page is larger than 5 MB, so it was not read"

    decide!(site, admin, "page", "1", "keep")

    assert outcomes(migrate!(site, admin, rows), "page")["1"] ==
             {:skipped, "waits_for_repair"}

    repaired = %{"page" => [page(1, "<p>Red</p>"), page(2, "<p>Blue</p>")]}
    assert {:created, _note} = outcomes(migrate!(site, admin, repaired), "page")["1"]
    assert Enum.any?(pages(site), &(&1 =~ "Red"))
  end

  test "an imported page that can no longer be read keeps what the site has, and may be left out",
       %{site: site, admin: admin} do
    migrate!(site, admin, %{"page" => [page(1, "<p>Blue</p>")]})
    rows = %{"page" => [page(1, @deep)]}
    assert outcomes(migrate!(site, admin, rows), "page")["1"] == {:undecided, @unread}

    decide!(site, admin, "page", "1", "leave_out")
    assert outcomes(migrate!(site, admin, rows), "page")["1"] == {:skipped, "left_out_by_admin"}
    assert [template] = pages(site)
    assert template =~ "Blue"
    refute template =~ "Hidden words"
  end

  test "a comment and a category's name that cannot be read wait too", %{site: site, admin: admin} do
    [comment | comments] =
      Enum.sort_by(recorded("comments"), &(&1["type"] != "comment" or &1["status"] != "approved"))

    [category | categories] = recorded("categories")

    stub!(%{
      "/wp-json/wp/v2/comments" => json([put_in(comment, ["content", "raw"], @deep) | comments]),
      "/wp-json/wp/v2/categories" => json([Map.put(category, "name", @deep) | categories])
    })

    run = site |> wordpress!(admin) |> import!(admin)
    assert outcomes(run, "category")[to_string(category["id"])] == {:undecided, @unread}
    assert item(site, "category", to_string(category["id"])).title == nil
    assert outcomes(run, "comment")[to_string(comment["id"])] == {:undecided, @unread}

    refute Comment
           |> Ash.read!(tenant: site.id, authorize?: false)
           |> Enum.any?(&(&1.content =~ "Hidden words"))
  end

  test "a menu that cannot be read waits, and the site's other menus are read" do
    block = ~s|<!-- wp:navigation-link {"label":"Blue","url":"/blue"} /-->|
    posts = for {id, raw} <- [{1, @deep <> block}, {2, block}], do: navigation(id, raw)
    assert [deep, read] = WordPress.menus([], [], posts, "http://old.example.com")

    assert {:ok, %{source_id: "navigation-1", title: "Menu 1", attrs: %{"unread" => "depth"}}} =
             WordPress.normalize(deep, "menu", %{})

    assert {:ok, %{attrs: %{"items" => [%{"title" => "Blue"}]}}} =
             WordPress.normalize(read, "menu", %{})
  end

  defp navigation(id, raw),
    do: %{"id" => id, "title" => %{"raw" => "Menu #{id}"}, "content" => %{"raw" => raw}}

  test "an Elementor widget that cannot be read is left out of its page, and the run names it" do
    widgets = [
      %{"elType" => "widget", "widgetType" => "heading", "settings" => %{"title" => "Blue"}},
      %{"elType" => "widget", "widgetType" => "html", "settings" => %{"html" => @deep}}
    ]

    row = %{
      "id" => 7,
      "title" => %{"raw" => "Landing"},
      "content" => %{"raw" => ""},
      "meta" => %{
        "_elementor_edit_mode" => "builder",
        "_elementor_data" => JSON.encode!(widgets)
      }
    }

    assert {:ok, %{content: [%{html: html}], attrs: %{"unread_parts" => ["html"]}}} =
             WordPress.normalize(row, "page", %{})

    assert html =~ "Blue"
    refute html =~ "Hidden words"
  end

  test "the run names the parts that were left out", %{site: site, admin: admin} do
    row = "<p>Blue</p>" |> then(&page(1, &1)) |> Map.put("unread_parts", ["html", "Offer"])
    run = migrate!(site, admin, %{"page" => [row]})
    assert {:created, note} = outcomes(run, "page")["1"]
    assert "unread_parts: html, Offer" in String.split(note, "; ")

    assert unmarked(MigrationRun.reason_label("unread_parts: html, Offer")) ==
             "Left out because it could not be read: html, Offer"
  end
end
