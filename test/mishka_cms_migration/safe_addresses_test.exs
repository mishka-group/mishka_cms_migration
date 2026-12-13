# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.SafeAddressesTest do
  @moduledoc """
  Every address the migration reaches is checked before it is reached (see "Safe addresses" in
  `MishkaCmsMigration.Source`): the export file a run is handed by its address, the WordPress site
  a run connects to, and the files an import downloads. An agent, a call whose context carries
  `shared.hub`, is checked on any node; a person is checked unless the node allows private
  addresses, which only `config/dev.exs` and `config/test.exs` do.

  Each class of address that leads inside the server's own network is refused through `create`,
  in SafeFetch's own words, with nothing asked of it. Names resolve through
  `MishkaCmsMigration.Test.Resolver` and every answer comes from a `Req.Test` stub, so nothing here
  reaches the network.
  """
  use MishkaCmsMigration.DataCase, async: false

  import MishkaCmsMigration.Test.WordPress, only: [stub!: 0]

  alias MishkaCmsMigration.Resources.Changes.SourceFile
  alias MishkaCmsMigration.Sources.WordPress
  alias MishkaCmsMigration.Test.Resolver

  @hub %{shared: %{hub: %{}}}
  @private "The address points inside a private network."

  @export """
  <?xml version="1.0" encoding="UTF-8"?>
  <rss version="2.0" xmlns:wp="http://wordpress.org/export/1.2/">
  <channel>
  <title>Small blog</title>
  <link>https://small.example.com/</link>
  <wp:wxr_version>1.2</wp:wxr_version>
  </channel>
  </rss>
  """

  @refused [
    {"http://files.example.com", "Only an https:// address is accepted."},
    {"https://user:secret@files.example.com",
     "An address with a user name or password is not accepted."},
    {"https://nowhere.test", "The address's host could not be found."},
    {"https://127.0.0.1", @private},
    {"https://localhost", @private},
    {"https://0.0.0.0", @private},
    {"https://10.1.2.3", @private},
    {"https://172.16.0.9", @private},
    {"https://192.168.1.1", @private},
    {"https://100.64.0.1", @private},
    {"https://169.254.169.254/latest", @private},
    {"https://metadata.test", @private},
    {"https://inside.test", @private},
    {"https://both.test", @private},
    {"https://[::1]", @private},
    {"https://[::ffff:127.0.0.1]", @private},
    {"https://[fd00:ec2::254]", @private},
    {"https://[fe80::1]", @private}
  ]

  @posts_only Path.expand("../fixtures/wordpress/wxr/posts-only.xml", __DIR__)

  setup do
    site = create_site!()
    %{site: site, admin: migration_admin!(site)}
  end

  describe "the export file handed by its address" do
    test "is refused to an agent for every address inside the server's network, asking nothing and keeping no copy",
         ctx do
      asked = serve(&xml/1)
      before = kept_files()

      for {address, sentence} <- @refused do
        assert {:error, %Ash.Error.Invalid{errors: [%{field: :file_address} = error]}} =
                 file_run(ctx, address <> "/export.xml", context: @hub)

        assert said(error) == sentence, address
      end

      refute_received {^asked, _host}
      assert kept_files() == before
    end

    test "is downloaded for an agent from the public address its name was checked at", ctx do
      asked = serve(&xml/1)

      assert {:ok, run} =
               file_run(ctx, "https://files.example.com/exports/small.xml", context: @hub)

      on_exit(fn -> File.rm(run.connection["file"]) end)

      public = Resolver.public()
      assert_received {^asked, ^public}
      assert File.read!(run.connection["file"]) == @export
      assert Path.dirname(run.connection["file"]) == SourceFile.files_dir()
    end

    test "is refused to an agent when it answers another kind of file or sends the request on",
         ctx do
      before = kept_files()

      for {answer, sentence} <- [
            {&Plug.Conn.send_resp(&1, 200, @export),
             "The address answered a kind of file that is not accepted here."},
            {&(&1
               |> Plug.Conn.put_resp_header("location", "https://127.0.0.1/export.xml")
               |> Plug.Conn.send_resp(302, "")),
             "The address sends the request on too many times."}
          ] do
        asked = serve(answer)

        assert {:error, %Ash.Error.Invalid{errors: [%{field: :file_address} = error]}} =
                 file_run(ctx, "https://files.example.com/export.xml", context: @hub)

        assert said(error) == sentence
        assert_received {^asked, _public}
        refute_received {^asked, _redirected}
      end

      assert kept_files() == before
    end

    test "is refused to a person on a node that does not allow private addresses", ctx do
      private_addresses(false)
      asked = serve(&xml/1)

      for {address, sentence} <- Enum.take(@refused, 6) do
        assert {:error, %Ash.Error.Invalid{errors: [%{field: :file_address} = error]}} =
                 file_run(ctx, address <> "/export.xml")

        assert said(error) == sentence, address
      end

      refute_received {^asked, _host}
    end

    test "is downloaded as typed for a person on a node that allows private addresses", ctx do
      asked = serve(&xml/1)

      assert {:ok, run} = file_run(ctx, "http://localhost:8089/export.xml")
      on_exit(fn -> File.rm(run.connection["file"]) end)

      assert_received {^asked, "localhost"}
      assert File.read!(run.connection["file"]) == @export
    end
  end

  describe "the WordPress site a run connects to" do
    test "is refused to an agent for every address inside the server's network, on the connection, asking nothing",
         ctx do
      stub!()

      for {address, sentence} <- @refused, not String.contains?(address, "[") do
        assert {:error, %Ash.Error.Invalid{errors: [%{field: :connection} = error]}} =
                 wordpress_run(ctx, address, context: @hub)

        assert said(error) == sentence, address
      end

      refute_received {:wordpress_request, _conn}
    end

    test "is refused for an agent at an IPv6 address inside the server's network, by the source itself as well as by the run's host",
         ctx do
      stub!()

      for {address, sentence} <- @refused, String.contains?(address, "[") do
        assert {:error, %Ash.Error.Invalid{}} = wordpress_run(ctx, address, context: @hub)

        assert WordPress.connect(%{"url" => address, "user" => "admin", agent?: true}, "pw") ==
                 {:error, {:unsafe_address, sentence}}
      end

      refute_received {:wordpress_request, _conn}
    end

    test "is asked for an agent at the public address its name was checked at", ctx do
      stub!()

      assert {:ok, run} = wordpress_run(ctx, "https://wp.example.com", context: @hub)
      assert run.source_host == "wp.example.com"

      public = Resolver.public()
      assert_received {:wordpress_request, %{host: ^public, request_path: "/wp-json/"}}
    end

    test "follows no redirect, so one to a private address is never asked", ctx do
      test = self()

      Req.Test.stub(WordPress, fn conn ->
        send(test, {:wordpress_request, conn})

        conn
        |> Plug.Conn.put_resp_header("location", "https://127.0.0.1/wp-json/")
        |> Plug.Conn.send_resp(301, "")
      end)

      assert {:error, %Ash.Error.Invalid{errors: [%{field: :connection} = error]}} =
               wordpress_run(ctx, "https://wp.example.com", context: @hub)

      assert said(error) == "No WordPress site answers at this address."

      public = Resolver.public()
      assert_received {:wordpress_request, %{host: ^public}}
      refute_received {:wordpress_request, _redirected}
    end

    test "is refused to a person on a node that does not allow private addresses, and a public one is asked where it was checked",
         ctx do
      private_addresses(false)
      stub!()

      assert {:error, %Ash.Error.Invalid{errors: [%{field: :connection} = error]}} =
               wordpress_run(ctx, "http://localhost:8089")

      assert said(error) == "Only an https:// address is accepted."
      refute_received {:wordpress_request, _conn}

      assert {:ok, _run} = wordpress_run(ctx, "https://wp.example.com")

      public = Resolver.public()
      assert_received {:wordpress_request, %{host: ^public}}
    end
  end

  describe "the files an import downloads" do
    test "are left out, and asked for nothing, when an export file names a host the node may not reach",
         ctx do
      stub!()
      run = file_run!(ctx)
      private_addresses(false)

      run = run |> dry_run!(ctx.admin) |> import!(ctx.admin)

      media =
        for %{kind: "media", outcome: outcome, reason: reason} <- run.report.entries,
            do: {outcome, reason}

      assert media != []
      assert {:skipped, "unsafe_address"} in media

      assert Enum.all?(
               media,
               &(&1 in [{:skipped, "unsafe_address"}, {:skipped, "type_not_allowed"}])
             )

      refute_received {:wordpress_request, %{request_path: "/wp-content/uploads/" <> _}}
    end
  end

  defp file_run(ctx, address, opts \\ []) do
    MishkaCmsMigration.MigrationRun
    |> Ash.Changeset.for_create(
      :create,
      %{source: "wordpress_file", file_address: address},
      [actor: ctx.admin, tenant: ctx.site.id] ++ opts
    )
    |> Ash.create()
  end

  defp wordpress_run(ctx, address, opts \\ []) do
    MishkaCmsMigration.MigrationRun
    |> Ash.Changeset.for_create(
      :create,
      %{
        source: "wordpress",
        connection: %{"url" => address, "user" => "admin"},
        secret: "app password"
      },
      [actor: ctx.admin, tenant: ctx.site.id] ++ opts
    )
    |> Ash.create()
  end

  defp file_run!(ctx) do
    staged =
      Path.join(System.tmp_dir!(), "gervaz_#{System.unique_integer([:positive])}_export.xml")

    File.cp!(@posts_only, staged)
    on_exit(fn -> File.rm(staged) end)

    run =
      MishkaCmsMigration.create_run!(
        %{source: "wordpress_file", file: [%{path: staged, client_name: "export.xml"}]},
        actor: ctx.admin,
        tenant: ctx.site.id
      )

    on_exit(fn -> File.rm(run.connection["file"]) end)
    run
  end

  defp serve(answer) do
    test = self()
    asked = make_ref()

    Req.Test.stub(SourceFile, fn conn ->
      send(test, {asked, conn.host})
      answer.(conn)
    end)

    asked
  end

  defp xml(conn),
    do:
      conn
      |> Plug.Conn.put_resp_content_type("application/xml")
      |> Plug.Conn.send_resp(200, @export)

  defp private_addresses(allowed?) do
    Application.put_env(:mishka_cms_migration, :allow_private_addresses, allowed?)
    on_exit(fn -> Application.put_env(:mishka_cms_migration, :allow_private_addresses, true) end)
  end

  defp said(error), do: MishkaGervaz.Errors.translate_error(error.message, error.vars)

  defp kept_files, do: SourceFile.files_dir() |> Path.join("*.xml") |> Path.wildcard()
end
