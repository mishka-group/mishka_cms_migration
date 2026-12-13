# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Agent.ActionsTest do
  @moduledoc """
  The migration's agent actions run through the maps `MishkaCmsMigration.Plugins.AgentActions`
  declares, the way the CMS hub runs them: a site admin runs `action` on its own site's tenant, a
  master runs `master_action`, or `action` on the site it names when there is no twin. An agent
  prepares a run as the New import window does, with no window: it reads what a run can be given
  (`import_choices`), creates the run with the export file handed by its address or its content,
  starts its dry run, which writes nothing on the site, reads what it found, and starts its import.

  A site admin is refused another site, a user without the migration area everything, and every
  answer to a conflict waiting as "needs your decision" is a person's alone.
  """
  use MishkaCmsMigration.DataCase, async: false

  alias MishkaCmsCore.Agent.Actions
  alias MishkaCmsMigration.MigrationRun
  alias MishkaCmsMigration.Plugins.AgentActions
  alias MishkaCmsMigration.Resources.Changes.SourceFile

  @areas ["admin:dashboard:migration"]

  @export """
  <?xml version="1.0" encoding="UTF-8"?>
  <rss version="2.0" xmlns:wp="http://wordpress.org/export/1.2/">
  <channel>
  <title>Small blog</title>
  <link>https://small.example.com/</link>
  <wp:wxr_version>1.2</wp:wxr_version>
  <item><title>Hello</title><link>https://small.example.com/hello/</link>
  <wp:post_id>1</wp:post_id><wp:post_name>hello</wp:post_name><wp:status>publish</wp:status>
  <wp:post_type>post</wp:post_type></item>
  </channel>
  </rss>
  """

  @address "https://files.example.com/exports/small.xml"

  setup do
    for {plugin, event} <- fake_plugins(), do: register_plugin!(plugin, event)

    site = create_site!()
    other = create_site!()

    %{
      site: site,
      other: other,
      admin: migration_admin!(site, @areas),
      other_admin: migration_admin!(other, @areas),
      master: create_user_with_permissions!(@areas),
      nobody: create_user!(site_id: site.id)
    }
  end

  describe "the rules" do
    test "a dry run runs alone, while creating a run and starting an import ask a person first" do
      assert %{rule: nil, type: :update} = declared!("migration:migration_run:start_dry_run")
      assert %{rule: nil} = declared!("migration:migration_run:dry_run_items")

      assert %{rule: :ask, master_action: :master_create} =
               declared!("migration:migration_run:create")

      assert %{rule: :ask} = declared!("migration:migration_run:start_import")
      assert %{rule: :ask} = declared!("migration:migration_run:import_items")
    end

    test "cancelling a run, which deletes its file and secret for good, is a person's alone" do
      assert %{rule: :person} = declared!("migration:migration_run:cancel")
    end

    test "no agent answers a conflict waiting for a decision on its own" do
      for name <- ~w(choose decide_keep decide_import decide) do
        assert %{rule: :person} = declared!("migration:migration_item:" <> name), name
      end

      assert %{rule: :ask, master_action: :master_leave_out} =
               declared!("migration:migration_item:leave_out")

      assert %{rule: nil, type: :read} =
               declared!("migration:migration_item:waiting_for_decision")

      assert %{rule: nil} = declared!("migration:migration_item:bring_back")
    end

    test "the jobs' own steps and rows are no tool at all" do
      names = AgentActions |> Actions.actions() |> MapSet.new(& &1.name)

      for name <- ~w(migration_run:run_import migration_run:finish_import migration_run:fail
                     migration_item:record migration_item:record_plan migration_log:record) do
        refute MapSet.member?(names, "migration:" <> name), name
      end
    end
  end

  describe "migration:migration_run:import_choices" do
    setup do
      %{map: declared!("migration:migration_run:import_choices")}
    end

    test "is a read with its master twin", %{map: map} do
      assert %{action: :import_choices, master_action: :master_import_choices, type: :action} =
               map

      assert %{rule: nil, open_to: :staff} = map
    end

    test "a site admin reads what a new run of its own site can be given", ctx do
      assert {:ok, choices} = act(ctx.map, :action, %{}, actor: ctx.admin, tenant: ctx.site.id)

      sources = Map.new(choices.sources, &{&1.id, &1})

      assert %{label: "WordPress", file: nil, connection: connection} = sources["wordpress"]

      assert Enum.map(connection, &{&1.name, &1.secret}) ==
               [{"url", false}, {"user", false}, {"secret", true}]

      assert %{connection: [], file: %{accept: [".xml"], max_size: 100_000_000}} =
               sources["wordpress_file"]

      assert %{label: "Fake"} = sources["fake"]

      bring = Map.new(choices.bring, &{&1.name, &1})
      assert %{type: "toggle", default: true} = bring["bring_posts"]
      assert %{default: false} = bring["comments"]

      assert %{type: "select", default: "connect", options: options} =
               Enum.find(choices.choices, &(&1.name == "authors"))

      assert Enum.map(options, & &1.value) == ["connect", "create"]
      assert Enum.all?(choices.languages, &(is_binary(&1.code) and is_binary(&1.name)))
    end

    test "offers the site's own pages for the posts list, and no other site's", ctx do
      page = create_page!(site_id: ctx.site.id, path: "/news")
      foreign = create_page!(site_id: ctx.other.id, path: "/elsewhere")

      assert {:ok, choices} = act(ctx.map, :action, %{}, actor: ctx.admin, tenant: ctx.site.id)

      values = posts_page_values(choices)

      assert Enum.take(values, 3) == ["source", "front", "blog"]
      assert page.id in values
      refute foreign.id in values
    end

    test "a site admin is refused another site's and the master twin", ctx do
      assert {:error, %Ash.Error.Forbidden{}} =
               act(ctx.map, :action, %{}, actor: ctx.admin, tenant: ctx.other.id)

      assert {:error, _master_only} =
               act(ctx.map, :master_action, %{site_id: ctx.site.id}, actor: ctx.admin)
    end

    test "a user without the migration area is refused", ctx do
      assert {:error, %Ash.Error.Forbidden{}} =
               act(ctx.map, :action, %{}, actor: ctx.nobody, tenant: ctx.site.id)
    end

    test "a master reads them for the site it names, or with no site, no site's pages and the installation's languages",
         ctx do
      page = create_page!(site_id: ctx.other.id, path: "/news")

      assert {:ok, named} =
               act(ctx.map, :master_action, %{site_id: ctx.other.id}, actor: ctx.master)

      assert page.id in posts_page_values(named)

      assert {:ok, none} = act(ctx.map, :master_action, %{}, actor: ctx.master)
      assert Enum.map(none.languages, & &1.code) == MishkaCmsCore.Runtime.Languages.site(nil)
      assert posts_page_values(none) == ["source", "front", "blog"]
      assert Enum.map(none.sources, & &1.id) == Enum.map(named.sources, & &1.id)
    end
  end

  describe "a run an agent prepares, starts and reads" do
    setup do
      %{
        create: declared!("migration:migration_run:create"),
        dry_run: declared!("migration:migration_run:start_dry_run"),
        import: declared!("migration:migration_run:start_import"),
        runs: declared!("migration:migration_run:read")
      }
    end

    test "a site admin hands the export as its content, and the dry run writes nothing", ctx do
      assert {:ok, run} =
               create(ctx.create, :action, %{file_content: Base.encode64(@export)},
                 actor: ctx.admin,
                 tenant: ctx.site.id
               )

      on_exit(fn -> File.rm(run.connection["file"]) end)

      assert {run.site_id, run.source_host, run.extra["name"]} ==
               {ctx.site.id, "small.example.com", "Small blog"}

      assert File.read!(run.connection["file"]) == @export

      assert {:ok, %{status: :dry_running}} =
               step(ctx.dry_run, run, actor: ctx.admin, tenant: ctx.site.id)

      assert %{success: 1, failure: 0} = Oban.drain_queue(queue: :migration)

      assert {:ok, [%{id: id, status: :dry_run} = read]} =
               read(ctx.runs, :action, actor: ctx.admin, tenant: ctx.site.id)

      assert id == run.id

      assert [%{kind: "post", source_id: "1"}] =
               Enum.filter(read.report.entries, &(&1.kind == "post"))

      assert imported_items(ctx.site) == []

      assert {:ok, %{status: :importing}} =
               step(ctx.import, read, actor: ctx.admin, tenant: ctx.site.id)
    end

    test "another site's admin does not find the run, nor starts it, nor reaches the site", ctx do
      {:ok, run} =
        create(ctx.create, :action, %{file_content: Base.encode64(@export)},
          actor: ctx.admin,
          tenant: ctx.site.id
        )

      on_exit(fn -> File.rm(run.connection["file"]) end)

      assert {:ok, []} = read(ctx.runs, :action, actor: ctx.other_admin, tenant: ctx.other.id)

      assert {:error, %Ash.Error.Forbidden{}} =
               step(ctx.dry_run, run, actor: ctx.other_admin, tenant: ctx.site.id)

      before = kept_files()

      assert {:error, %Ash.Error.Forbidden{}} =
               create(ctx.create, :action, %{file_content: Base.encode64(@export)},
                 actor: ctx.other_admin,
                 tenant: ctx.site.id
               )

      assert kept_files() == before

      assert %{status: :pending} =
               MishkaCmsMigration.get_run!(run.id, tenant: ctx.site.id, authorize?: false)
    end

    test "a user without the migration area creates and reads nothing", ctx do
      before = kept_files()

      assert {:error, %Ash.Error.Forbidden{}} =
               create(ctx.create, :action, %{file_content: Base.encode64(@export)},
                 actor: ctx.nobody,
                 tenant: ctx.site.id
               )

      assert {:error, %Ash.Error.Forbidden{}} =
               read(ctx.runs, :action, actor: ctx.nobody, tenant: ctx.site.id)

      assert kept_files() == before
    end

    test "a master hands the export by its address on the site it names, and starts it there",
         ctx do
      serve(fn conn -> Plug.Conn.send_resp(conn, 200, @export) end)

      assert {:ok, run} =
               create(
                 ctx.create,
                 :master_action,
                 %{site_id: ctx.other.id, file_address: @address},
                 actor: ctx.master
               )

      on_exit(fn -> File.rm(run.connection["file"]) end)

      assert {run.site_id, run.user_id, run.source_host} ==
               {ctx.other.id, ctx.master.id, "small.example.com"}

      assert Path.dirname(run.connection["file"]) == SourceFile.files_dir()
      assert Bitwise.band(File.stat!(run.connection["file"]).mode, 0o777) == 0o600
      assert File.read!(run.connection["file"]) == @export

      assert {:ok, %{status: :dry_running}} =
               step(ctx.dry_run, run, actor: ctx.master, tenant: ctx.other.id)

      assert %{success: 1, failure: 0} = Oban.drain_queue(queue: :migration)
      assert imported_items(ctx.other) == []

      assert {:ok, runs} = read(ctx.runs, :master_action, actor: ctx.master)
      assert %{status: :dry_run} = Enum.find(runs, &(&1.id == run.id))
    end
  end

  describe "the export file handed without the window" do
    setup do
      %{create: declared!("migration:migration_run:create")}
    end

    test "is refused when it is handed more than one way", ctx do
      serve(fn conn -> Plug.Conn.send_resp(conn, 200, @export) end)

      assert {:error, %Ash.Error.Invalid{errors: [%{field: :file} = error]}} =
               file_run(ctx, %{file_address: @address, file_content: Base.encode64(@export)})

      assert said(error) == "Hand the file over once: as an upload, an address or its content."
    end

    test "is refused by an address that is not an .xml file over http or https", ctx do
      for address <- [
            "https://files.example.com/exports/small.zip",
            "ftp://files.example.com/small.xml",
            "files.example.com/small.xml",
            "https:///small.xml"
          ] do
        assert {:error, %Ash.Error.Invalid{errors: [%{field: :file_address} = error]}} =
                 file_run(ctx, %{file_address: address})

        assert said(error) =~ "Give the address of the .xml file", address
      end
    end

    test "is refused by an address that does not answer with the file, and no copy is kept",
         ctx do
      before = kept_files()

      for answer <- [
            &Plug.Conn.send_resp(&1, 404, "Not Found"),
            &(&1
              |> Plug.Conn.put_resp_header("location", "https://elsewhere.example.com/")
              |> Plug.Conn.send_resp(302, "")),
            &Req.Test.transport_error(&1, :econnrefused)
          ] do
        serve(answer)

        assert {:error, %Ash.Error.Invalid{errors: [%{field: :file_address} = error]}} =
                 file_run(ctx, %{file_address: @address})

        assert said(error) =~ "The address did not give the file:"
      end

      assert kept_files() == before
    end

    test "is refused by an address whose file passes the upload's 100 MB", ctx do
      serve(fn conn -> Plug.Conn.send_resp(conn, 200, :binary.copy("a", 100_000_001)) end)

      before = kept_files()

      assert {:error, %Ash.Error.Invalid{errors: [%{field: :file_address} = error]}} =
               file_run(ctx, %{file_address: @address})

      assert said(error) == "The file is larger than 100 MB."
      assert kept_files() == before
    end

    test "is refused by a content that is not base64", ctx do
      assert {:error, %Ash.Error.Invalid{errors: [%{field: :file_content} = error]}} =
               file_run(ctx, %{file_content: "not base64 at all!"})

      assert said(error) == "The file's content is not base64."
    end

    test "that is not an export is refused on the file in the window's words, and no copy is kept",
         ctx do
      serve(fn conn -> Plug.Conn.send_resp(conn, 200, "Some notes, not an export.") end)
      before = kept_files()

      for handed <- [
            %{file_content: Base.encode64("Some notes, not an export.")},
            %{file_address: @address}
          ] do
        assert {:error, %Ash.Error.Invalid{errors: [%{field: :file} = error]}} =
                 file_run(ctx, handed)

        assert said(error) =~ "This is not a WordPress export file, or it is damaged."
      end

      assert kept_files() == before
      assert Ash.read!(MigrationRun, actor: ctx.admin, tenant: ctx.site.id) == []
    end

    test "is taken by a source that reads a file alone", ctx do
      assert {:ok, run} =
               create(
                 ctx.create,
                 :action,
                 %{
                   source: "fake",
                   source_host: "old.example.com",
                   connection: %{"items" => %{}},
                   secret: "letmein",
                   file_content: Base.encode64(@export)
                 },
                 actor: ctx.admin,
                 tenant: ctx.site.id
               )

      refute Map.has_key?(run.connection, "file")
    end
  end

  defp declared!(name) do
    AgentActions
    |> Actions.actions()
    |> Enum.find(&(&1.name == name))
    |> tap(&assert(&1, "#{name} is not declared"))
  end

  defp act(map, twin, input, opts) do
    map.resource
    |> Ash.ActionInput.for_action(Map.fetch!(map, twin), input, opts)
    |> Ash.run_action()
  end

  defp create(map, twin, input, opts) do
    input = Map.put_new(input, :source, "wordpress_file")

    map.resource
    |> Ash.Changeset.for_create(Map.fetch!(map, twin), input, opts)
    |> Ash.create()
  end

  defp step(map, record, opts) do
    record
    |> Ash.Changeset.for_update(map.action, %{}, opts)
    |> Ash.update()
  end

  defp read(map, twin, opts) do
    map.resource
    |> Ash.Query.for_read(Map.fetch!(map, twin), %{}, opts)
    |> Ash.read()
  end

  defp file_run(ctx, handed),
    do: create(ctx.create, :action, handed, actor: ctx.admin, tenant: ctx.site.id)

  defp serve(answer), do: Req.Test.stub(SourceFile, answer)

  defp said(error), do: MishkaGervaz.Errors.translate_error(error.message, error.vars)

  defp kept_files, do: SourceFile.files_dir() |> Path.join("*.xml") |> Path.wildcard()

  defp posts_page_values(choices),
    do:
      choices.choices
      |> Enum.find(&(&1.name == "posts_page"))
      |> Map.fetch!(:options)
      |> Enum.map(& &1.value)
end
